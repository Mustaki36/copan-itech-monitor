create function itech_private.storage_mutate(p_id uuid,p_expected timestamptz,p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $storage$
declare actor_id uuid:=auth.uid(); old_row public.itech_storage_locations%rowtype; new_row public.itech_storage_locations%rowtype;
begin
 if actor_id is null or not exists(select 1 from public.itech_members m where m.user_id=actor_id and m.active) then raise exception 'Acceso no autorizado' using errcode='42501';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>12000 then raise exception 'Datos inválidos';end if;
 perform pg_advisory_xact_lock(6092027);
 if p_id is null then
 insert into public.itech_storage_locations(code,module,slot,area,description,status,note)
 values(upper(btrim(p_data->>'code')),(p_data->>'module')::int,(p_data->>'slot')::int,btrim(p_data->>'area'),coalesce(p_data->>'description',''),coalesce(p_data->>'status','unverified'),coalesce(p_data->>'note','')) returning * into new_row;
 else
 select * into strict old_row from public.itech_storage_locations l where l.id=p_id for update;
 if p_expected is distinct from old_row.updated_at then raise exception 'Ubicación modificada; recarga antes de editar' using errcode='40001';end if;
 -- Physical identity remains stable; relocation requires a separate audited workflow.
 update public.itech_storage_locations l set area=coalesce(p_data->>'area',old_row.area),description=coalesce(p_data->>'description',old_row.description),status=coalesce(p_data->>'status',old_row.status),note=coalesce(p_data->>'note',old_row.note),updated_at=clock_timestamp() where l.id=p_id returning * into new_row;
 end if;
 insert into public.itech_storage_audit(location_id,actor,before_data,after_data) values(new_row.id,actor_id,case when p_id is null then null else to_jsonb(old_row) end,to_jsonb(new_row));
 return to_jsonb(new_row);
end $storage$;
revoke all on function itech_private.storage_mutate(uuid,timestamptz,jsonb) from public,anon,authenticated;
grant execute on function itech_private.storage_mutate(uuid,timestamptz,jsonb) to authenticated;
create function public.itech_storage_mutate(p_id uuid,p_expected timestamptz,p_data jsonb) returns jsonb language sql security invoker set search_path=pg_catalog as $storage$select itech_private.storage_mutate(p_id,p_expected,p_data)$storage$;
revoke all on function public.itech_storage_mutate(uuid,timestamptz,jsonb) from public,anon;
grant execute on function public.itech_storage_mutate(uuid,timestamptz,jsonb) to authenticated;
