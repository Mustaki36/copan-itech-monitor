-- AUD-PR-001. Apply this file in one transaction after the complete v0.02.3 release.
-- Existing workspace JSON, record revisions, assignments and PM snapshots stay byte-for-byte intact.
lock table public.itech_workspace in share row exclusive mode;

-- Refuse a pre-use rollback once any workspace operation has been committed.
create table itech_private.pr_types_release_checkpoint (
  workspace_id text primary key,
  revision bigint not null,
  dataset_md5 text not null
);
alter table itech_private.pr_types_release_checkpoint enable row level security;
revoke all on itech_private.pr_types_release_checkpoint from public,anon,authenticated;
insert into itech_private.pr_types_release_checkpoint
  select id,revision,md5(dataset::text) from public.itech_workspace where id='main';

create table itech_private.pr_types (
  type_id uuid primary key default gen_random_uuid(),
  label text not null check (label=btrim(label) and length(label) between 1 and 120),
  archived boolean not null default false,
  is_printer boolean generated always as (type_id='00000000-0000-4000-8000-000000000001'::uuid) stored,
  check (not is_printer or (not archived and label='Printer'))
);
create unique index pr_types_label on itech_private.pr_types(lower(label));
alter table itech_private.pr_types enable row level security;
revoke all on itech_private.pr_types from public,anon,authenticated;
insert into itech_private.pr_types(type_id,label) values
  ('00000000-0000-4000-8000-000000000001','Printer'),
  ('00000000-0000-4000-8000-000000000002','Equipo'),
  ('00000000-0000-4000-8000-000000000003','Conjunto');

-- Every legacy identity came from the printer-specific v0.02.3 registry, including retired records.
alter table itech_private.pr_identity add column type_id uuid not null
  default '00000000-0000-4000-8000-000000000001' references itech_private.pr_types;
create index pr_identity_type_id on itech_private.pr_identity(type_id);
create index pr_assignments_active_ris on itech_private.pr_assignments(ris_id) where ended_at is null;

-- Retain the original implementation for unchanged RIS and assignment operations. Only the
-- new dispatcher and reader are callable by members. The public invoker RPC names stay stable.
alter function itech_private.catalog_state() rename to catalog_state_v023;
alter function itech_private.catalog_apply(uuid,bigint,jsonb) rename to catalog_apply_v023;
revoke all on function itech_private.catalog_state_v023(),itech_private.catalog_apply_v023(uuid,bigint,jsonb)
  from public,anon,authenticated;

create function itech_private.catalog_state()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare state jsonb:=itech_private.catalog_state_v023(); all_prs jsonb; printers_only jsonb;
begin
  with assets as (
    select j.ordinality,t.is_printer,j.value||jsonb_build_object('typeId',t.type_id,
      'typeLabel',t.label,'isPrinter',t.is_printer) as asset
    from jsonb_array_elements(state->'printers') with ordinality j
    join itech_private.pr_identity i on i.printer_id=(j.value->>'recordId')::uuid
    join itech_private.pr_types t on t.type_id=i.type_id
  ) select coalesce(jsonb_agg(asset order by ordinality),'[]'::jsonb),
    coalesce(jsonb_agg(asset order by ordinality) filter(where is_printer),'[]'::jsonb)
    into all_prs,printers_only from assets;
  return state||jsonb_build_object('prs',all_prs,'printers',printers_only,
    'prTypes',(select jsonb_agg(jsonb_build_object('recordId',t.type_id,'label',t.label,
        'isPrinter',t.is_printer,'archived',t.archived) order by t.is_printer desc,lower(t.label),t.type_id)
        from itech_private.pr_types t),
    'assignments',(select coalesce(jsonb_agg(j.value||jsonb_build_object('prId',j.value->'printerId')
        order by j.ordinality),'[]'::jsonb) from jsonb_array_elements(state->'assignments') with ordinality j));
end $$;

create function itech_private.catalog_apply(p_operation uuid,p_expected bigint,p_request jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  action text:=p_request->>'action'; actor_id uuid; w public.itech_workspace%rowtype;
  prior itech_private.catalog_operations%rowtype; target_id uuid; requested_type uuid;
  selected itech_private.pr_types%rowtype; old_type itech_private.pr_types%rowtype;
  previous jsonb; outcome jsonb; stamp timestamptz; asset jsonb; assets jsonb; pos integer;
  code text:=upper(btrim(p_request->>'code')); new_label text:=btrim(p_request->>'label');
  model text:=btrim(coalesce(p_request->>'model','')); serial_no text:=btrim(coalesce(p_request->>'serial',''));
begin
  if action in ('ris_create','ris_edit','ris_archive','assign') then
    return itech_private.catalog_apply_v023(p_operation,p_expected,p_request);
  end if;
  actor_id:=itech_private.require_module_member(true);
  if p_operation is null or p_expected is null or action is null or action not in
    ('pr_create','pr_edit','pr_type_create','pr_type_edit','pr_type_archive') then
    raise exception 'Operación de catálogo inválida' using errcode='22023';
  end if;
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
  if action in ('pr_type_create','pr_create') then target_id:=gen_random_uuid();
  else
    target_id:=(p_request->>'id')::uuid;
    if target_id is null then raise exception 'Selecciona un registro' using errcode='22023'; end if;
  end if;
  if action in ('pr_type_create','pr_type_edit','pr_type_archive') then
    if action in ('pr_type_create','pr_type_edit') and
       (jsonb_typeof(p_request->'label') is distinct from 'string' or length(new_label) not between 1 and 120) then
      raise exception 'Indica un nombre de tipo de 1 a 120 caracteres' using errcode='22023';
    end if;
    if action='pr_type_create' then
      insert into itech_private.pr_types(type_id,label) values(target_id,new_label);
    else
      select * into strict selected from itech_private.pr_types where type_id=target_id;
      if selected.is_printer then raise exception 'El nombre y el estado del tipo Printer están protegidos' using errcode='23514'; end if;
      previous:=jsonb_build_object('label',selected.label,'archived',selected.archived,'isPrinter',selected.is_printer);
      if action='pr_type_edit' then
        if selected.archived then raise exception 'Reactiva el tipo de PR antes de editarlo' using errcode='23514'; end if;
        update itech_private.pr_types set label=new_label where type_id=target_id;
      else
        if jsonb_typeof(p_request->'archived') is distinct from 'boolean' then
          raise exception 'Estado de tipo inválido' using errcode='22023';
        end if;
        if (p_request->>'archived')::boolean and exists(
          select from itech_private.pr_identity where type_id=target_id) then
          raise exception 'Los tipos asignados a un PR deben conservarse activos' using errcode='23514';
        end if;
        update itech_private.pr_types set archived=(p_request->>'archived')::boolean where type_id=target_id;
      end if;
    end if;
  else
    if action='pr_edit' then
      select j.value,(j.ordinality-1)::int into strict asset,pos
        from jsonb_array_elements(w.dataset->'printer') with ordinality j where j.value->>'recordId'=target_id::text;
      if coalesce(asset->>'archived','false')='true' then raise exception 'El PR está archivado' using errcode='23514'; end if;
      if asset ? 'history' and jsonb_typeof(asset->'history')<>'array' then
        raise exception 'Verifica el historial de atributos antes de editar' using errcode='23514'; end if;
      select t.* into strict old_type from itech_private.pr_types t join itech_private.pr_identity i using(type_id)
        where i.printer_id=target_id;
      previous:=(asset-'history')||jsonb_build_object('typeId',old_type.type_id,'typeLabel',old_type.label,'isPrinter',old_type.is_printer);
    end if;
    -- Older printer-only clients send no typeId. They keep the existing classification on edits.
    if p_request ? 'typeId' then requested_type:=(p_request->>'typeId')::uuid;
    else requested_type:=coalesce(old_type.type_id,'00000000-0000-4000-8000-000000000001'); end if;
    select * into selected from itech_private.pr_types where type_id=requested_type and not archived;
    if not found then raise exception 'Selecciona un tipo de PR activo' using errcode='23514'; end if;
    if length(model)>120 or length(serial_no)>120 or (selected.is_printer and model='') then
      raise exception 'Verifica el modelo y la serie. El modelo es obligatorio para un printer.' using errcode='22023'; end if;
    if action='pr_create' then
      if code is null or code !~ '^PR-[0-9]{1,30}$' then raise exception 'Identificador PR inválido' using errcode='22023'; end if;
      insert into itech_private.pr_identity(printer_id,code,type_id) values(target_id,code,selected.type_id);
      asset:=jsonb_build_object('machine',code,'recordId',target_id,'date',stamp,'ris','');
    else
      if old_type.is_printer and not selected.is_printer and exists(
        select from itech_private.module_installation_candidate m where m.printer=asset->>'machine' and m.ended_at is null) then
        raise exception 'Retira primero el módulo i-Tech instalado en este PR' using errcode='23514'; end if;
      update itech_private.pr_identity set type_id=selected.type_id where printer_id=target_id;
      asset:=asset||jsonb_build_object('history',coalesce(asset->'history','[]'::jsonb)||jsonb_build_array(
        jsonb_build_object('changedAt',stamp,'actor',actor_id,'reason','Edición de atributos','previous',previous)));
    end if;
    asset:=asset||jsonb_build_object('model',model,'serial',serial_no,'typeId',selected.type_id,'isPrinter',selected.is_printer,'updatedAt',stamp);
    if action='pr_create' then assets:=(w.dataset->'printer')||jsonb_build_array(asset);
    else assets:=jsonb_set(w.dataset->'printer',array[pos::text],asset); end if;
  end if;
  outcome:=jsonb_build_object('id',target_id,'action',action,'revision',w.revision+1,'operationId',p_operation,'duplicate',false);
  if previous is not null then outcome:=outcome||jsonb_build_object('previous',previous); end if;
  insert into itech_private.catalog_operations values(p_operation,actor_id,w.revision,p_request,outcome,stamp);
  if assets is null then perform itech_private.module_touch(actor_id);
  else update public.itech_workspace set dataset=jsonb_set(w.dataset,'{printer}',assets),updated_by=actor_id,
      updated_at=stamp,revision=w.revision+1 where id='main'; end if;
  return outcome;
end $$;

-- Check the permanent catalog at the server for new printer-specific work. Historical
-- inspections, replacements, closed cycles, PM events and generic inventory remain accessible.
create function itech_private.guard_pr_type_events()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare family text;
begin
  if new.id<>'main' then return new; end if;
  foreach family in array array['inspection','replacement'] loop
    if new.dataset->family is distinct from old.dataset->family and exists (
      select from jsonb_array_elements(new.dataset->family) e
      where not exists(select from jsonb_array_elements(old.dataset->family) o
        where o->>'recordId'=e->>'recordId' and o->>'equipment'=e->>'equipment')
        and not exists(select from itech_private.pr_identity i join itech_private.pr_types t using(type_id)
          where upper(btrim(i.code))=upper(btrim(e->>'equipment')) and t.is_printer)
    ) then raise exception 'Esta intervención i-Tech requiere un PR de tipo printer' using errcode='23514'; end if;
  end loop;
  return new;
end $$;
create trigger zz_itech_pr_type_events before update of dataset on public.itech_workspace
  for each row execute function itech_private.guard_pr_type_events();

create function itech_private.guard_pr_type_installation()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if not exists(select from itech_private.pr_identity i join itech_private.pr_types t using(type_id)
      where upper(btrim(i.code))=upper(btrim(new.printer)) and t.is_printer) then
    raise exception 'La instalación de un módulo i-Tech requiere un PR de tipo printer' using errcode='23514'; end if;
  return new;
end $$;
create trigger itech_installation_pr_type before insert on itech_private.module_installation_candidate
  for each row execute function itech_private.guard_pr_type_installation();

revoke all on function itech_private.guard_pr_type_events(),itech_private.guard_pr_type_installation(),
  itech_private.catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb) from public,anon,authenticated;
grant execute on function itech_private.catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb) to authenticated;
notify pgrst,'reload schema';
