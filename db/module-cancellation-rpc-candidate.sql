-- QA candidate only; requires lifecycle tables and deployed inventory contract.
begin;
create table itech_private.lifecycle_supervisor_candidate(user_id uuid primary key);
alter table itech_private.lifecycle_supervisor_candidate enable row level security;
revoke all on itech_private.lifecycle_supervisor_candidate from public,anon,authenticated;
create function itech_private.cancel_replacement_candidate(p_id uuid,p_operation uuid,p_kind text,p_reason text,p_reference text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); w jsonb; r jsonb; prior record; result jsonb;
begin
 if actor is null or not exists(select 1 from public.itech_members where user_id=actor and active) or not exists(select 1 from itech_private.lifecycle_supervisor_candidate where user_id=actor) then raise exception 'Acceso no autorizado' using errcode='42501'; end if;
 if p_id is null or p_operation is null or p_kind is null or p_kind not in ('documentary','physical_return') or length(btrim(coalesce(p_reason,''))) not between 1 and 300 or length(coalesce(p_reference,''))>150 then raise exception 'Solicitud inválida'; end if;
 if p_kind='physical_return' and nullif(btrim(coalesce(p_reference,'')),'') is null then raise exception 'Referencia física requerida'; end if;
 select dataset into strict w from public.itech_workspace where id='main' for update;
 select * into prior from itech_private.replacement_cancellation_candidate where replacement_id=p_id;
 if found then
  if prior.operation_id=p_operation and prior.actor=actor and prior.kind=p_kind and prior.reason=btrim(p_reason) and prior.reference is not distinct from nullif(btrim(coalesce(p_reference,'')),'') then return jsonb_build_object('replacementId',p_id,'duplicate',true); end if;
  raise exception 'Reemplazo ya anulado';
 end if;
 select value into r from jsonb_array_elements(w->'replacement') where value->>'recordId'=p_id::text;
 if not found or nullif(r->>'inventoryOperationId','') is null then raise exception 'Reemplazo vinculado no encontrado'; end if;
 if p_kind='physical_return' then
  result:=public.itech_inventory_apply(p_operation,jsonb_build_object('action','reverse','reverseOf',r->>'inventoryOperationId','reason',btrim(p_reason),'reference',btrim(p_reference)));
 end if;
 insert into itech_private.replacement_cancellation_candidate(replacement_id,operation_id,kind,reason,reference,actor) values(p_id,p_operation,p_kind,btrim(p_reason),nullif(btrim(coalesce(p_reference,'')),''),actor);
 return jsonb_build_object('replacementId',p_id,'duplicate',false,'inventoryResult',result);
end $$;
revoke all on function itech_private.cancel_replacement_candidate(uuid,uuid,text,text,text) from public,anon,authenticated;
-- Intentionally not exposed until supervisor authorization, read model, and integration tests pass.
commit;
