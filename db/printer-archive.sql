-- AUD-001. Apply after module-rpc.sql. Retain equipment, history and audit events.
begin;

create table itech_private.printer_archive_events (
  operation_id uuid primary key,
  printer_id uuid not null,
  actor uuid not null,
  archived boolean not null,
  base_revision bigint not null,
  revision bigint not null unique,
  recorded_at timestamptz not null default clock_timestamp(),
  check (revision = base_revision + 1)
);
alter table itech_private.printer_archive_events enable row level security;
revoke all on itech_private.printer_archive_events from public, anon, authenticated;

create function itech_private.guard_printer_archive()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare kind text;
begin
  if new.dataset->'printer' is distinct from old.dataset->'printer' then
    if exists (
      select from jsonb_array_elements(new.dataset->'printer') n
      left join jsonb_array_elements(old.dataset->'printer') o on o->>'recordId'=n->>'recordId'
      where (n ? 'archived' and n->'archived' is distinct from o->'archived'
             and jsonb_typeof(n->'archived') <> 'boolean')
        or ((coalesce(n->>'archived','false')='true') <> (coalesce(o->>'archived','false')='true')
          and not exists (select from itech_private.printer_archive_events e
                           where new.id='main' and e.revision=new.revision and e.base_revision=old.revision
                             and e.printer_id::text=n->>'recordId' and e.actor=auth.uid()
                             and e.archived=(n->>'archived'='true')))

    ) then raise exception 'El archivado y la reactivación requieren la operación de supervisor' using errcode='42501'; end if;
    if exists (
      select from jsonb_array_elements(old.dataset->'printer') o
      join jsonb_array_elements(new.dataset->'printer') n on o->>'recordId'=n->>'recordId'
      where n->>'machine' is distinct from o->>'machine'
        and (o->>'archived'='true'
          or exists (select from jsonb_array_elements((old.dataset->'inspection')||(old.dataset->'replacement')) h
                     where h->>'equipment'=o->>'machine')
          or exists (select from itech_private.module_installation_candidate i where i.printer=o->>'machine'))
    ) then raise exception 'El identificador de un PR archivado o con historial se conserva' using errcode='23514'; end if;
  end if;

  foreach kind in array array['inspection','replacement'] loop
    if new.dataset->kind is distinct from old.dataset->kind and exists (
      select from jsonb_array_elements(new.dataset->kind) entry
      where not exists (select from jsonb_array_elements(old.dataset->kind) prior
                        where prior->>'recordId'=entry->>'recordId' and prior->>'equipment'=entry->>'equipment')
        and (not exists (select from jsonb_array_elements(new.dataset->'printer') p
                         where p->>'machine'=entry->>'equipment')
             or exists (select from jsonb_array_elements(new.dataset->'printer') p
                        where p->>'machine'=entry->>'equipment' and p->>'archived'='true'))
    ) then raise exception 'La intervención requiere un PR activo' using errcode='23514'; end if;
  end loop;
  return new;
end $$;

-- Runs after stable record IDs have been assigned by itech_persist_records_v051.
create trigger zz_itech_printer_archive before update of dataset on public.itech_workspace
for each row execute function itech_private.guard_printer_archive();

create function itech_private.guard_installation_printer()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if exists (select from public.itech_workspace w, lateral jsonb_array_elements(w.dataset->'printer') p
             where w.id='main' and p->>'machine'=new.printer and p->>'archived'='true') then
    raise exception 'La instalación requiere un PR activo' using errcode='23514';
  end if;
  return new;
end $$;
create trigger itech_installation_printer before insert on itech_private.module_installation_candidate
for each row execute function itech_private.guard_installation_printer();

create function itech_private.set_printer_archive(p_operation uuid,p_printer uuid,p_archived boolean,p_expected bigint)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor_id uuid := itech_private.require_module_member(true);
  w public.itech_workspace%rowtype; prior itech_private.printer_archive_events%rowtype;
  current_printer jsonb; pos integer; confirmed_revision bigint;
begin
  if p_operation is null or p_printer is null or p_archived is null or p_expected is null then
    raise exception 'Faltan el equipo, la operación o la revisión' using errcode='22023';
  end if;
  select * into strict w from public.itech_workspace where id='main' for update;
  select * into prior from itech_private.printer_archive_events where operation_id=p_operation;
  if found then
    if (prior.printer_id,prior.actor,prior.archived,prior.base_revision)
       is distinct from (p_printer,actor_id,p_archived,p_expected) then
      raise exception 'El identificador corresponde a otra operación' using errcode='23505';
    end if;
    confirmed_revision:=prior.revision;
  else
    if w.revision<>p_expected then raise exception 'La revisión cambió. Actualiza el equipo antes de confirmar.' using errcode='40001'; end if;
    select p.value, (p.ordinality-1)::integer into strict current_printer,pos
      from jsonb_array_elements(w.dataset->'printer') with ordinality p where p.value->>'recordId'=p_printer::text;
    if (coalesce(current_printer->>'archived','false')='true')=p_archived then
      raise exception 'El equipo ya tiene el estado solicitado' using errcode='22023';
    end if;
    confirmed_revision:=w.revision+1;
    insert into itech_private.printer_archive_events(operation_id,printer_id,actor,archived,base_revision,revision)
      values(p_operation,p_printer,actor_id,p_archived,p_expected,confirmed_revision);
    update public.itech_workspace set revision=confirmed_revision,updated_by=actor_id,updated_at=clock_timestamp(),
      dataset=jsonb_set(w.dataset,array['printer',pos::text],
                        current_printer||jsonb_build_object('archived',p_archived,'updatedAt',clock_timestamp()))
      where id='main';
  end if;
  return jsonb_build_object('operationId',p_operation,'printerId',p_printer,'archived',p_archived,'revision',confirmed_revision);
end $$;
create function public.itech_printer_archive(p_operation uuid,p_printer uuid,p_archived boolean,p_expected bigint)
returns jsonb language sql security invoker set search_path=pg_catalog as $$
  select itech_private.set_printer_archive(p_operation,p_printer,p_archived,p_expected)
$$;
revoke all on function itech_private.guard_printer_archive(),itech_private.guard_installation_printer(),
  itech_private.set_printer_archive(uuid,uuid,boolean,bigint),public.itech_printer_archive(uuid,uuid,boolean,bigint)
from public,anon,authenticated;
grant execute on function itech_private.set_printer_archive(uuid,uuid,boolean,bigint),
  public.itech_printer_archive(uuid,uuid,boolean,bigint) to authenticated;
notify pgrst,'reload schema';
commit;
