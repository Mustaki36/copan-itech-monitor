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
rollback;
