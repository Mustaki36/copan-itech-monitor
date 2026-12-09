\set ON_ERROR_STOP on
begin;
\ir ../db/storage-locations.sql
\ir ../db/storage-mutations.sql
\ir ../db/storage-inventory-integration.sql
do $storage$
begin
 if (select count(*) from public.itech_storage_locations)<>70 then raise exception 'Seed count mismatch';end if;
 if (select count(*) from public.itech_storage_locations where status='out_of_service')<>3 then raise exception 'OOS count mismatch';end if;
end $storage$;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $storage$
declare r jsonb; loc uuid; v timestamptz;
begin
 select id,updated_at into loc,v from public.itech_storage_locations where code='MOD1-01';
 r:=public.itech_storage_mutate(loc,v,'{"status":"active"}');
 if r->>'status'<>'active' then raise exception 'Activation failed';end if;
 if (select count(*) from public.itech_storage_audit)<>1 then raise exception 'Audit mismatch';end if;
 begin perform public.itech_storage_mutate(loc,v,'{"status":"archived"}');raise exception 'Stale write accepted';exception when serialization_failure then null;end;
end $storage$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $storage$begin
 if (select count(*) from public.itech_storage_locations)<>0 then raise exception 'RLS leak';end if;
 begin perform public.itech_storage_mutate(null,null,'{}');raise exception 'Unauthorized write';exception when insufficient_privilege then null;end;
end $storage$;
reset role;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $storage$
declare loc uuid; bad uuid; r jsonb; item jsonb; req jsonb; before_count bigint;
begin
 select id into loc from public.itech_storage_locations where code='MOD1-01';
 select id into bad from public.itech_storage_locations where code='MOD2-05';
 req:=jsonb_build_object('action','new','part','STORAGE-TEST','location','Storage · Módulo 1','drawer','1','quantity',4,'reason','Storage test','storageLocationId',loc);
 r:=itech_private.inventory_apply_v053(gen_random_uuid(),req);
 select value into item from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'inventory') where value->>'part'='STORAGE-TEST';
 if item->>'storageLocationId' is distinct from loc::text or item->>'quantity' is distinct from '4' then raise exception 'Storage association mismatch';end if;
 select count(*) into before_count from itech_private.inventory_movements_v053;
 begin
 perform itech_private.inventory_apply_v053(gen_random_uuid(),req||jsonb_build_object('part','REJECTED','storageLocationId',bad,'location','Storage · Módulo 2','drawer','5'));
 raise exception 'OOS accepted' using errcode='XX000';
 exception when raise_exception then if sqlerrm<>'Ubicación física no verificada o fuera de servicio' then raise;end if;end;
 if (select count(*) from itech_private.inventory_movements_v053)<>before_count then raise exception 'Rejected movement changed audit';end if;
end $storage$;
rollback;
