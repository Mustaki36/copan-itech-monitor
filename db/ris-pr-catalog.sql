-- v0.02.3. One transaction, additive. Preserve the four workspace record families
-- and their IDs, order, revision, payloads, audit records and realtime channel.
lock table public.itech_workspace in share row exclusive mode;

create table itech_private.ris_catalog (
  ris_id uuid primary key default gen_random_uuid(),
  code text not null check (btrim(code) <> ''),
  label text not null default '',
  archived boolean not null default false
);
create unique index ris_catalog_code on itech_private.ris_catalog(upper(btrim(code)));
create table itech_private.pr_identity (
  printer_id uuid primary key,
  code text not null check (btrim(code) <> '')
);
create unique index pr_identity_code on itech_private.pr_identity(upper(btrim(code)));
create table itech_private.pr_assignments (
  assignment_id uuid primary key default gen_random_uuid(),
  printer_id uuid not null references itech_private.pr_identity,
  ris_id uuid not null references itech_private.ris_catalog,
  from_ris_id uuid references itech_private.ris_catalog,
  started_at timestamptz,
  ended_at timestamptz,
  observed_at timestamptz not null,
  actor uuid,
  source text not null check(source in ('assignment','transfer','legacy_observed','legacy_transfer')),
  operation_id uuid unique,
  check (ended_at is null or started_at is null or ended_at>=started_at)
);
create unique index pr_assignments_current on itech_private.pr_assignments(printer_id) where ended_at is null;
create table itech_private.catalog_operations (
  operation_id uuid primary key, actor uuid not null, base_revision bigint not null,
  request jsonb not null, result jsonb not null, occurred_at timestamptz not null,
  unique(base_revision)
);
create table itech_private.catalog_baseline (
  workspace_id text primary key, revision bigint not null, dataset_md5 text not null,
  captured_at timestamptz not null default clock_timestamp()
);
alter table itech_private.ris_catalog enable row level security;
alter table itech_private.pr_identity enable row level security;
alter table itech_private.pr_assignments enable row level security;
alter table itech_private.catalog_operations enable row level security;
alter table itech_private.catalog_baseline enable row level security;
revoke all on itech_private.ris_catalog, itech_private.pr_identity, itech_private.pr_assignments,
  itech_private.catalog_operations, itech_private.catalog_baseline from public,anon,authenticated;
insert into itech_private.catalog_baseline(workspace_id,revision,dataset_md5)
  select id,revision,md5(dataset::text) from public.itech_workspace where id='main';

-- Reuse the permanent IDs. Retired PRs reserve their original identifiers as well.
-- Conflicting identifiers abort this transaction; do not fold possible physical assets together.
insert into itech_private.pr_identity(printer_id,code)
select record_id,payload->>'machine' from itech_private.workspace_records where workspace_id='main' and kind='printer';

-- Only infer an installation date from a contiguous, explicitly dated series of
-- reassignments. The original snapshot remains accessible even for irregular histories.
do $migration$
declare p jsonb; change jsonb; history jsonb; previous_code text; current_code text;
  ended timestamptz; started timestamptz; observed timestamptz:=clock_timestamp();
  location_id uuid; origin_id uuid; pr_id uuid; trustworthy boolean; link record;
begin
  for p in select value from public.itech_workspace w,lateral jsonb_array_elements(w.dataset->'printer')
    where w.id='main' loop
    current_code:=nullif(btrim(p->>'ris'),''); pr_id:=(p->>'recordId')::uuid;
    if not exists(select from itech_private.pr_identity where printer_id=pr_id and code=p->>'machine') then
      raise exception 'La identidad del PR difiere del registro persistido';
    end if;
    if current_code is null then continue; end if;
    history:=case when jsonb_typeof(p->'history')='array' then p->'history' else '[]'::jsonb end;
    trustworthy:=jsonb_array_length(history)>0; started:=null; origin_id:=null;
    -- A change to another attribute may have omitted a location change. Keep
    -- such histories as raw evidence, without constructing unverifiable intervals.
    for link in select value as entry,lead(value#>>'{previous,ris}',1,current_code) over(order by ordinality) as dest
      from jsonb_array_elements(history) with ordinality order by ordinality loop
      change:=link.entry; previous_code:=nullif(btrim(change#>>'{previous,ris}'),'');
      if change->>'reason' is distinct from 'Reasignación RIS' or previous_code is null
        or change#>>'{previous,machine}' is distinct from p->>'machine'
        or previous_code=link.dest or nullif(btrim(link.dest),'') is null
        or coalesce(change->>'changedAt','') !~ '^\d{4}-\d\d-\d\dT.*(Z|[+-]\d\d:\d\d)$' then
        trustworthy:=false; exit;
      end if;
      begin ended:=(change->>'changedAt')::timestamptz;
      exception when data_exception then trustworthy:=false; exit; end;
      if ended>observed or ended<=started then trustworthy:=false; exit; end if;
      started:=ended;
    end loop;
    started:=null;
    if trustworthy then
      for change in select value from jsonb_array_elements(history) with ordinality order by ordinality loop
        previous_code:=btrim(change#>>'{previous,ris}'); ended:=(change->>'changedAt')::timestamptz;
        insert into itech_private.ris_catalog(code) values(previous_code) on conflict do nothing;
        select ris_id into strict location_id from itech_private.ris_catalog where code=previous_code;
        insert into itech_private.pr_assignments(printer_id,ris_id,from_ris_id,started_at,ended_at,observed_at,source)
        values(pr_id,location_id,origin_id,started,ended,coalesce(started,ended),
          case when started is null then 'legacy_observed' else 'legacy_transfer' end);
        origin_id:=location_id; started:=ended;
      end loop;
    end if;
    insert into itech_private.ris_catalog(code) values(current_code) on conflict do nothing;
    select ris_id into strict location_id from itech_private.ris_catalog where code=current_code;
    insert into itech_private.pr_assignments(printer_id,ris_id,from_ris_id,started_at,observed_at,source)
    values(pr_id,location_id,origin_id,started,coalesce(started,observed),
      case when started is null then 'legacy_observed' else 'legacy_transfer' end);
  end loop;
end $migration$;

create function itech_private.can_assign_pr(p_actor uuid)
returns boolean language sql stable set search_path=pg_catalog as $$
  select exists(select from public.itech_members where user_id=p_actor and active
    and (role in ('technician','supervisor') or exists(select from itech_private.lifecycle_supervisor_candidate where user_id=p_actor)))
$$;
create function itech_private.catalog_state()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor_id uuid:=itech_private.require_module_member(false);
begin
  return (select jsonb_build_object(
    'revision',w.revision,'canManage',exists(select from itech_private.lifecycle_supervisor_candidate where user_id=actor_id),
    'canAssign',itech_private.can_assign_pr(actor_id),'printers',w.dataset->'printer',
    'ris',coalesce((select jsonb_agg(jsonb_build_object('recordId',r.ris_id,'code',r.code,'label',r.label,'archived',r.archived,
      'history',coalesce((select jsonb_agg(jsonb_build_object('changedAt',o.occurred_at,'actor',o.actor,
        'action',o.result->>'action','previous',o.result->'previous') order by o.base_revision)
        from itech_private.catalog_operations o where o.result->>'id'=r.ris_id::text and o.result ? 'previous'),'[]'::jsonb)) order by r.code)
      from itech_private.ris_catalog r),'[]'::jsonb),
    'assignments',coalesce((select jsonb_agg(jsonb_build_object(
      'assignmentId',a.assignment_id,'printerId',a.printer_id,'pr',p.code,'risId',r.ris_id,'ris',r.code,'fromRis',f.code,
      'startedAt',a.started_at,'endedAt',a.ended_at,'observedAt',a.observed_at,'actor',a.actor,
      'source',a.source,'operationId',a.operation_id) order by a.observed_at,a.started_at nulls first,a.assignment_id)
      from itech_private.pr_assignments a join itech_private.pr_identity p on p.printer_id=a.printer_id
      join itech_private.ris_catalog r on r.ris_id=a.ris_id left join itech_private.ris_catalog f on f.ris_id=a.from_ris_id),'[]'::jsonb))
    from public.itech_workspace w where w.id='main');
end $$;

create function itech_private.catalog_apply(p_operation uuid,p_expected bigint,p_request jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare action text:=p_request->>'action'; actor_id uuid:=itech_private.require_module_member(action is distinct from 'assign');
  w public.itech_workspace%rowtype; prior itech_private.catalog_operations%rowtype;
  destination itech_private.ris_catalog%rowtype; old_assignment itech_private.pr_assignments%rowtype;
  target_id uuid; printer jsonb; pos int; stamp timestamptz; outcome jsonb; new_list jsonb; prior_attributes jsonb;
  code text:=btrim(p_request->>'code'); new_label text:=btrim(coalesce(p_request->>'label',''));
  model text:=btrim(coalesce(p_request->>'model','')); serial_no text:=btrim(coalesce(p_request->>'serial',''));
begin
  if p_operation is null or p_expected is null or action is null or action not in
    ('ris_create','ris_edit','ris_archive','pr_create','pr_edit','assign') then
    raise exception 'Operación de catálogo inválida' using errcode='22023';
  end if;
  if action='assign' and not itech_private.can_assign_pr(actor_id) then
    raise exception 'La asignación requiere un técnico activo o supervisor' using errcode='42501'; end if;
  select * into strict w from public.itech_workspace where id='main' for update;
  select * into prior from itech_private.catalog_operations where operation_id=p_operation;
  if found then
    if (prior.actor,prior.request,prior.base_revision) is distinct from (actor_id,p_request,p_expected) then
      raise exception 'Identificador de operación ya utilizado' using errcode='23505';
    end if;
    return prior.result||jsonb_build_object('duplicate',true);
  end if;
  if w.revision<>p_expected then raise exception 'La revisión cambió. Actualiza el catálogo.' using errcode='40001'; end if;
  stamp:=clock_timestamp();
  if length(new_label)>120 or length(model)>120 or length(serial_no)>120 then raise exception 'Atributo demasiado largo' using errcode='22023'; end if;
  if action in ('pr_create','pr_edit') and model='' then raise exception 'El modelo es obligatorio' using errcode='22023'; end if;
  if action in ('pr_create','ris_create') then target_id:=gen_random_uuid();
  else
    target_id:=(p_request->>'id')::uuid;
    if target_id is null then raise exception 'Selecciona un equipo' using errcode='22023'; end if;
  end if;
  if action in ('ris_edit','ris_archive') then
    select jsonb_build_object('code',r.code,'label',r.label,'archived',r.archived) into strict prior_attributes
    from itech_private.ris_catalog r where r.ris_id=target_id;
  end if;
  case action
  when 'ris_create' then
    if code is null or code !~ '^[0-9]{1,30}$' then raise exception 'Identificador RIS inválido' using errcode='22023'; end if;
    insert into itech_private.ris_catalog(ris_id,code,label) values(target_id,code,new_label);
  when 'ris_edit' then
    if (prior_attributes->>'archived')::boolean then raise exception 'El RIS está archivado' using errcode='23514'; end if;
    update itech_private.ris_catalog r set label=new_label where r.ris_id=target_id;
    if not found then raise exception 'El RIS no existe' using errcode='P0002'; end if;
  when 'ris_archive' then
    if jsonb_typeof(p_request->'archived') is distinct from 'boolean' then raise exception 'Estado inválido' using errcode='22023'; end if;
    if (p_request->>'archived')::boolean and exists(select from itech_private.pr_assignments where ris_id=target_id and ended_at is null) then
      raise exception 'Traslada primero los PR asignados al RIS' using errcode='23514'; end if;
    update itech_private.ris_catalog set archived=(p_request->>'archived')::boolean where ris_id=target_id;
    if not found then raise exception 'El RIS no existe' using errcode='P0002'; end if;
  when 'pr_create' then
    code:=upper(code);
    if code is null or code !~ '^PR-[0-9]{1,30}$' then raise exception 'Identificador PR inválido' using errcode='22023'; end if;
    insert into itech_private.pr_identity(printer_id,code) values(target_id,code);
    printer:=jsonb_build_object('machine',code,'recordId',target_id,'model',model,'serial',serial_no,'ris','','date',stamp,'updatedAt',stamp);
    new_list:=(w.dataset->'printer')||jsonb_build_array(printer);
  else
    select j.value,(j.ordinality-1)::int into strict printer,pos from jsonb_array_elements(w.dataset->'printer') with ordinality j
      where j.value->>'recordId'=target_id::text;
    if coalesce(printer->>'archived','false')='true' then raise exception 'El PR está archivado' using errcode='23514'; end if;
    if action='assign' then
      select * into strict destination from itech_private.ris_catalog where ris_id=(p_request->>'risId')::uuid;
      if destination.archived then raise exception 'El RIS está archivado' using errcode='23514'; end if;
      select * into old_assignment from itech_private.pr_assignments where printer_id=target_id and ended_at is null;
      if old_assignment.ris_id=destination.ris_id then raise exception 'El PR ya está asignado a este RIS' using errcode='23514'; end if;
      update itech_private.pr_assignments set ended_at=stamp where assignment_id=old_assignment.assignment_id;
      insert into itech_private.pr_assignments(printer_id,ris_id,from_ris_id,started_at,observed_at,actor,source,operation_id)
        values(target_id,destination.ris_id,old_assignment.ris_id,stamp,stamp,actor_id,
        case when old_assignment.ris_id is null then 'assignment' else 'transfer' end,p_operation);
      printer:=printer||jsonb_build_object('ris',destination.code,'updatedAt',stamp);
    else
      if printer ? 'history' and jsonb_typeof(printer->'history')<>'array' then
        raise exception 'Verifica el historial de atributos antes de editar' using errcode='23514';
      end if;
      prior_attributes:=printer-'history';
      printer:=printer||jsonb_build_object('model',model,'serial',serial_no,'updatedAt',stamp,
        'history',coalesce(printer->'history','[]'::jsonb)||jsonb_build_array(
          jsonb_build_object('changedAt',stamp,'actor',actor_id,'reason','Edición de atributos','previous',prior_attributes)));

    end if;
    new_list:=jsonb_set(w.dataset->'printer',array[pos::text],printer);
  end case;
  outcome:=jsonb_build_object('id',target_id,'action',action,'revision',w.revision+1,'operationId',p_operation,'duplicate',false);
  if prior_attributes is not null then outcome:=outcome||jsonb_build_object('previous',prior_attributes); end if;
  insert into itech_private.catalog_operations values(p_operation,actor_id,w.revision,p_request,outcome,stamp);
  if new_list is null then perform itech_private.module_touch(actor_id);
  else
    update public.itech_workspace set dataset=jsonb_set(w.dataset,'{printer}',new_list),updated_by=actor_id,updated_at=stamp,revision=w.revision+1
      where id='main';
  end if;
  return outcome;
end $$;

-- The previous release also exposes an optimistic, whole-workspace save. Gate
-- every changed printer with the corresponding one-time receipt in THIS revision.
create function itech_private.guard_catalog_projection()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare rec record;
begin
  if old.id<>'main' then return new; end if;
  -- A lifecycle operation can touch only the revision. Cover those updates too
  -- so the revision attached to an old receipt can never be reused.
  if old.id is distinct from new.id or new.revision is distinct from old.revision+1 then
    raise exception 'La revisión de la proyección debe avanzar una sola vez' using errcode='40001';
  end if;
  if new.dataset->'printer' is not distinct from old.dataset->'printer' then return new; end if;
  for rec in select n as after_row,o as before_row from jsonb_array_elements(new.dataset->'printer') n
    full join jsonb_array_elements(old.dataset->'printer') o on n->>'recordId'=o->>'recordId'
    where n is distinct from o loop
    if rec.after_row is null then
      -- AUD-001 manifest/receipt independently validates approved removals. A
      -- physical transfer creates permanent trace even for an originally synthetic PR.
      if exists(select from itech_private.pr_assignments a where a.printer_id=(rec.before_row->>'recordId')::uuid
          and a.source<>'legacy_observed') then raise exception 'El PR conserva su historial de asignaciones' using errcode='23514'; end if;
      update itech_private.pr_assignments set ended_at=clock_timestamp()
        where printer_id=(rec.before_row->>'recordId')::uuid and ended_at is null;
      continue;
    end if;
    if rec.before_row is not null and rec.after_row-'archived'-'updatedAt'=rec.before_row-'archived'-'updatedAt'
       and rec.after_row->'archived' is distinct from rec.before_row->'archived' then continue; end if;
    if not exists(select from itech_private.catalog_operations x
        where x.base_revision=old.revision and (x.result->>'revision')::bigint=new.revision
          and x.actor=auth.uid() and x.result->>'id'=rec.after_row->>'recordId'
          and x.request->>'action' in ('pr_create','pr_edit','assign')) then
      raise exception 'Utiliza Gestión de RIS y PR para modificar el catálogo o la asignación' using errcode='42501';
    end if;
  end loop;
  return new;
end $$;
create trigger zzzz_itech_catalog_projection before update on public.itech_workspace
  for each row execute function itech_private.guard_catalog_projection();
create function public.itech_catalog_state() returns jsonb language sql stable security invoker set search_path=pg_catalog
  as $$select itech_private.catalog_state()$$;
create function public.itech_catalog_apply(p_operation uuid,p_expected bigint,p_request jsonb) returns jsonb
  language sql security invoker set search_path=pg_catalog as $$select itech_private.catalog_apply(p_operation,p_expected,p_request)$$;
revoke all on function itech_private.can_assign_pr(uuid),itech_private.guard_catalog_projection(),
  itech_private.catalog_state(),public.itech_catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb),
  public.itech_catalog_apply(uuid,bigint,jsonb) from public,anon,authenticated;
grant execute on function itech_private.catalog_state(),public.itech_catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb),
  public.itech_catalog_apply(uuid,bigint,jsonb) to authenticated;

do $$ begin
  if not exists(select from public.itech_workspace w join itech_private.catalog_baseline b on b.workspace_id=w.id
      where w.id='main' and w.revision=b.revision and md5(w.dataset::text)=b.dataset_md5)
    or exists(select from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'printer') p
      left join itech_private.pr_assignments a on a.printer_id=(p->>'recordId')::uuid and a.ended_at is null
      left join itech_private.ris_catalog r on r.ris_id=a.ris_id
      where w.id='main' and r.code is distinct from nullif(btrim(p->>'ris'),'')) then
    raise exception 'La migración difiere del origen';
  end if;
end $$;
notify pgrst,'reload schema';
