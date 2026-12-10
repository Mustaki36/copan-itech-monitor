-- Controlled retirement of individually approved test records. No operational row is
-- selected by this migration. A database administrator enrolls exact reviewed snapshots.
begin;
create table itech_private.test_record_manifest (
  kind text not null check(kind in ('printer','inventory','inspection','replacement')),
  record_id uuid not null,
  snapshot jsonb not null check(jsonb_typeof(snapshot)='object'),
  approval_ref text not null check(length(btrim(approval_ref)) between 1 and 160),
  enrolled_by name not null default session_user,
  enrolled_at timestamptz not null default clock_timestamp(),
  primary key(kind,record_id),
  check(snapshot->>'recordId' is not null and snapshot->>'recordId'=record_id::text)
);
create table itech_private.test_record_receipt (
  operation_id uuid primary key,
  kind text not null,
  record_id uuid not null,
  actor uuid not null,
  reason text not null check(length(btrim(reason)) between 1 and 160),
  result jsonb not null,
  occurred_at timestamptz not null default clock_timestamp(),
  unique(kind,record_id),
  foreign key(kind,record_id) references itech_private.test_record_manifest(kind,record_id)
);
alter table itech_private.test_record_manifest enable row level security;
alter table itech_private.test_record_receipt enable row level security;
revoke all on itech_private.test_record_manifest,itech_private.test_record_receipt from public,anon,authenticated;

-- A legacy client cannot silently delete through a whole-workspace UPDATE. Only the
-- exact record retired by a matching receipt may leave the projection, once.
create function itech_private.guard_test_record_retirement()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare k text; prior jsonb;
begin
  if new.id<>'main' then return new; end if;
  foreach k in array array['printer','inspection','replacement'] loop
    if old.dataset->k is not distinct from new.dataset->k then continue; end if;
    for prior in select value from jsonb_array_elements(old.dataset->k) o
      where not exists(select from jsonb_array_elements(new.dataset->k) n where n->>'recordId'=o->>'recordId') loop
      if not exists(select from itech_private.test_record_receipt r
        where r.kind=k and r.record_id::text=prior->>'recordId' and r.actor=auth.uid()
          and r.result->>'effect'='retired' and (r.result->>'revision')::bigint=new.revision)
      then raise exception 'La baja requiere un registro de prueba aprobado y un recibo de supervisor' using errcode='42501'; end if;
    end loop;
    if exists(select from jsonb_array_elements(new.dataset->k) n join itech_private.test_record_receipt r
      on r.record_id::text=n->>'recordId' and r.kind=k and r.result->>'effect'='retired')
    then raise exception 'El registro ya fue retirado' using errcode='23514'; end if;
  end loop;
  return new;
end $$;
create trigger zzz_itech_test_retirement before update of dataset on public.itech_workspace
for each row execute function itech_private.guard_test_record_retirement();
revoke all on function itech_private.guard_test_record_retirement() from public,anon,authenticated;

create function itech_private.test_record_options()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor_id uuid:=itech_private.require_module_member(false);
begin
  if not exists(select from itech_private.lifecycle_supervisor_candidate where user_id=actor_id)
    then return '[]'::jsonb; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('kind',m.kind,'recordId',m.record_id)),'[]'::jsonb)
    from itech_private.test_record_manifest m join itech_private.workspace_records r
      on r.workspace_id='main' and r.kind=m.kind and r.record_id=m.record_id and not r.retired and r.payload=m.snapshot
    where not exists(select from itech_private.test_record_receipt done where done.kind=m.kind and done.record_id=m.record_id));
end $$;
create or replace function public.itech_module_state() returns jsonb language sql stable security invoker set search_path=pg_catalog
as $$ select itech_private.module_state()||jsonb_build_object('testRecords',itech_private.test_record_options()) $$;

create function itech_private.retire_test_record(p_operation uuid,p_kind text,p_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  acting uuid:=itech_private.require_module_member(true);
  claim itech_private.test_record_manifest%rowtype; receipt itech_private.test_record_receipt%rowtype;
  w public.itech_workspace%rowtype; item jsonb; effect text; revised bigint; outcome jsonb;
  clean_reason text:=btrim(p_reason); ledger_reason text; adjust_id uuid; archive_id uuid; new_list jsonb;
begin
  if p_operation is null or p_id is null or p_kind is null or p_kind not in ('printer','inventory','inspection','replacement')
     or clean_reason is null or length(clean_reason) not between 1 and 160
    then raise exception 'Identificador, tipo o motivo inválido' using errcode='22023'; end if;
  select * into strict w from public.itech_workspace where id='main' for update;
  select * into receipt from itech_private.test_record_receipt where operation_id=p_operation;
  if found then
    if receipt.actor is distinct from acting or receipt.kind<>p_kind or receipt.record_id<>p_id or receipt.reason<>clean_reason
      then raise exception 'Identificador de baja ya utilizado' using errcode='23505'; end if;
    return receipt.result||jsonb_build_object('duplicate',true);
  end if;
  select * into claim from itech_private.test_record_manifest where kind=p_kind and record_id=p_id;
  if not found then raise exception 'Registro fuera del manifiesto de pruebas' using errcode='42501'; end if;
  if exists(select from itech_private.test_record_receipt where kind=p_kind and record_id=p_id)
    then raise exception 'La baja de esta prueba ya está registrada' using errcode='23505'; end if;
  select value into item from jsonb_array_elements(w.dataset->p_kind) where value->>'recordId'=p_id::text;
  if item is distinct from claim.snapshot then raise exception 'El registro cambió después de la autorización' using errcode='23514'; end if;
  if p_kind='printer' and (exists(select from jsonb_array_elements((w.dataset->'inspection')||(w.dataset->'replacement')) e where e->>'equipment'=item->>'machine')
       or exists(select from itech_private.module_installation_candidate i where i.printer=item->>'machine'))
    then raise exception 'El PR tiene historial asociado. Utiliza Archivar equipo.' using errcode='23514'; end if;
  if p_kind='inspection' and (nullif(item->>'moduleCycleId','') is not null or nullif(item->>'moduleId','') is not null)
    then raise exception 'La lectura conserva el historial de la serie física' using errcode='23514'; end if;
  ledger_reason:='Baja documental de prueba: '||clean_reason;
  if p_kind='inventory' then
    effect:='archived_stock';
    if coalesce(item->>'archived','false')='true' then raise exception 'Stock ya archivado' using errcode='23514'; end if;
    if itech_private.qty_v053(item->>'quantity')>0 then
      adjust_id:=gen_random_uuid();
      perform public.itech_inventory_apply(adjust_id,jsonb_build_object('action','adjust','recordId',p_id,
        'quantity','0','expected',item->>'quantity','reason',ledger_reason,'reference',p_operation::text));
    end if;
    archive_id:=gen_random_uuid();
    perform public.itech_inventory_apply(archive_id,jsonb_build_object('action','archive','recordId',p_id,
      'reason',ledger_reason,'reference',p_operation::text));
  elsif p_kind='replacement' and (nullif(item->>'inventoryOperationId','') is not null or exists(
    select from itech_private.module_installation_candidate where cycle_id=p_id)) then
    if exists(select from itech_private.module_installation_candidate where cycle_id=p_id and ended_at is null)
      then raise exception 'La instalación sigue abierta. Verifica primero la unidad física' using errcode='23514'; end if;
    effect:='documentary_cancellation';
    perform public.itech_module_cancel(p_id,p_operation,'documentary',ledger_reason,claim.approval_ref);
  else
    effect:='retired';
  end if;
  select revision into revised from public.itech_workspace where id='main';
  if effect='retired' then revised:=revised+1; end if;
  outcome:=jsonb_strip_nulls(jsonb_build_object('operationId',p_operation,'recordId',p_id,'kind',p_kind,
    'effect',effect,'revision',revised,'adjustmentId',adjust_id,'archiveId',archive_id,'duplicate',false));
  insert into itech_private.test_record_receipt(operation_id,kind,record_id,actor,reason,result)
    values(p_operation,p_kind,p_id,acting,clean_reason,outcome);
  if effect='retired' then
    select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) into new_list
      from jsonb_array_elements(w.dataset->p_kind) with ordinality where value->>'recordId'<>p_id::text;
    update public.itech_workspace set dataset=jsonb_set(w.dataset,array[p_kind],new_list),
      revision=revised,updated_at=clock_timestamp(),updated_by=acting where id='main';
  end if;
  return outcome;
end $$;

create function public.itech_retire_test_record(p_operation uuid,p_kind text,p_id uuid,p_reason text)
returns jsonb language sql security invoker set search_path=pg_catalog as $$
 select itech_private.retire_test_record(p_operation,p_kind,p_id,p_reason)
$$;
revoke all on function itech_private.test_record_options(),itech_private.retire_test_record(uuid,text,uuid,text),
  public.itech_retire_test_record(uuid,text,uuid,text) from public,anon,authenticated;
grant execute on function itech_private.test_record_options(),itech_private.retire_test_record(uuid,text,uuid,text),
  public.itech_retire_test_record(uuid,text,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
