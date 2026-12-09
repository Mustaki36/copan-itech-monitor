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
-- Isolated authenticated-claim movement acceptance; transaction rolled back below.
do $qa$
declare req jsonb; a uuid; b uuid; op uuid:=gen_random_uuid(); r jsonb; rev bigint; n bigint;
begin
 req:=jsonb_build_object('action','new','part','QA-MOVE','location','QA shelf A','quantity',5,'reason','QA opening');
 r:=itech_private.inventory_apply_v053(op,req); a:=(r->'balances'->0->>'stockId')::uuid;
 r:=itech_private.inventory_apply_v053(op,req); if not (r->>'duplicate')::boolean then raise exception 'Replay failed'; end if;
 begin perform itech_private.inventory_apply_v053(gen_random_uuid(),req); raise exception 'Duplicate accepted' using errcode='XX000'; exception when raise_exception then if sqlerrm not like 'El SP ya existe%' then raise;end if;end;
 r:=itech_private.inventory_apply_v053(gen_random_uuid(),req||jsonb_build_object('location','QA shelf B','quantity',0)); b:=(r->'balances'->0->>'stockId')::uuid;
 perform itech_private.inventory_apply_v053(gen_random_uuid(),jsonb_build_object('action','receive','recordId',a,'quantity',4,'reason','Compra recibida','reference','QA-PO'));
 perform itech_private.inventory_apply_v053(gen_random_uuid(),jsonb_build_object('action','transfer','recordId',a,'destinationId',b,'quantity',3,'reason','QA transfer'));
 perform itech_private.inventory_apply_v053(gen_random_uuid(),jsonb_build_object('action','adjust','recordId',b,'quantity',2,'expected',3,'reason','QA count'));
 select revision into rev from public.itech_workspace where id='main';
 select count(*) into n from itech_private.inventory_movements_v053;
 begin perform itech_private.inventory_apply_v053(gen_random_uuid(),jsonb_build_object('action','withdraw','recordId',a,'quantity',99,'reason','QA reject'));raise exception 'Negative accepted' using errcode='XX000';exception when raise_exception then if sqlerrm not like 'Existencias insuficientes%' then raise;end if;end;
 if (select revision from public.itech_workspace where id='main')<>rev or (select count(*) from itech_private.inventory_movements_v053)<>n then raise exception 'Rejected operation changed state';end if;
 if (select sum((v->>'quantity')::int) from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'inventory') v where v->>'part'='QA-MOVE')<>8 then raise exception 'Balance mismatch';end if;
 raise notice 'PASS isolated movement receipt, duplicate, transfer, adjustment, rejection and balance';
end $qa$;
rollback;
