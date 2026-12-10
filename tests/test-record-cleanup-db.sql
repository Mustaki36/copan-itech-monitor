\set ON_ERROR_STOP on
-- Run against module-rpc-db.sql's isolated schema, after installing test-record-cleanup.sql.
begin;
reset role;
do $$ begin
  if has_function_privilege('anon','public.itech_retire_test_record(uuid,text,uuid,text)','execute')
    or has_table_privilege('authenticated','itech_private.test_record_manifest','insert')
    or has_table_privilege('authenticated','itech_private.test_record_receipt','update')
  then raise exception 'Unprotected cleanup surface'; end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select public.itech_inventory_apply(gen_random_uuid(),'{"action":"new","part":"QA-RETIRE","location":"QA storage","quantity":"7","reason":"Fixture"}');
update public.itech_workspace set revision=revision+1,dataset=jsonb_set(dataset,'{printer}',dataset->'printer'||
 '[{"machine":"QA-RETIRE","ris":"QA-888"},{"machine":"QA-STALE","ris":"QA-777"}]'::jsonb) where id='main';
reset role;
insert into itech_private.test_record_manifest(kind,record_id,snapshot,approval_ref)
  select kind,record_id,payload,'QA synthetic only' from itech_private.workspace_records
  where workspace_id='main' and not retired and (payload->>'part'='QA-RETIRE'
    or payload->>'machine' in ('QA-RETIRE','QA-STALE','QA-PR-1')
    or (kind='replacement' and payload->>'inventoryOperationId'='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'));
set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$ begin
 if jsonb_array_length(public.itech_module_state()->'testRecords')<>0 then raise exception 'Manifest visible to member'; end if;
 begin
   perform public.itech_retire_test_record(gen_random_uuid(),'printer',gen_random_uuid(),'QA');
   raise exception 'Member cleanup allowed' using errcode='XX000';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ declare w jsonb; rec jsonb; marked uuid; stock uuid; cycle uuid; original_stock jsonb; ord int; op uuid:=gen_random_uuid(); r jsonb;
begin
 select dataset into w from public.itech_workspace where id='main';
 select (value->>'recordId')::uuid into strict marked from jsonb_array_elements(w->'printer') where value->>'machine'='QA-RETIRE';
 select (value->>'recordId')::uuid into strict stock from jsonb_array_elements(w->'inventory') where value->>'part'='QA-RETIRE';
 if jsonb_array_length(public.itech_module_state()->'testRecords')<>5 then raise exception 'Authorized selection mismatch'; end if;
 begin
  perform public.itech_retire_test_record(gen_random_uuid(),'printer',gen_random_uuid(),'QA');
  raise exception 'Unlisted UUID accepted' using errcode='XX000';
 exception when insufficient_privilege then null; end;
 begin
  perform public.itech_retire_test_record(gen_random_uuid(),'printer',(
    select (value->>'recordId')::uuid from jsonb_array_elements(w->'printer') where value->>'machine'='QA-PR-1'),'QA');
  raise exception 'PR with history removed' using errcode='XX000';
 exception when check_violation then null; end;
 select (ordinality-1)::int,value into ord,rec from jsonb_array_elements(w->'printer') with ordinality where value->>'machine'='QA-STALE';
 update public.itech_workspace set revision=revision+1,dataset=jsonb_set(dataset,array['printer',ord::text,'ris'],'"QA-000"') where id='main';
 begin
  perform public.itech_retire_test_record(gen_random_uuid(),'printer',(rec->>'recordId')::uuid,'QA');
  raise exception 'Changed snapshot accepted' using errcode='XX000';
 exception when check_violation then null; end;
 select (ordinality-1)::int into ord from jsonb_array_elements(w->'printer') with ordinality where value->>'recordId'=marked::text;
 begin
  update public.itech_workspace set revision=revision+1,dataset=dataset#-array['printer',ord::text] where id='main';
  raise exception 'Direct workspace deletion allowed' using errcode='XX000';
 exception when insufficient_privilege then null; end;
 r:=public.itech_retire_test_record(op,'printer',marked,'QA');
 if r->>'effect'<>'retired' or public.itech_retire_test_record(op,'printer',marked,'QA')->>'duplicate'<>'true' then raise exception 'Retirement retry mismatch'; end if;
 select (value->>'recordId')::uuid into strict cycle from jsonb_array_elements(w->'replacement')
   where value->>'inventoryOperationId'='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 original_stock:=w->'inventory';
 r:=public.itech_retire_test_record(gen_random_uuid(),'replacement',cycle,'Reemplazo de prueba previo');
 if r->>'effect'<>'documentary_cancellation' or not exists(
   select from jsonb_array_elements(public.itech_module_state()->'cycles') row_data
   where row_data->>'cycleId'=cycle::text and row_data#>>'{cancellation,kind}'='documentary')
   or (select dataset->'inventory' from public.itech_workspace where id='main') is distinct from original_stock
 then raise exception 'Documentary cleanup did not preserve linked stock and replacement'; end if;
 r:=public.itech_retire_test_record(gen_random_uuid(),'inventory',stock,'Prueba de baja documental');
 if r->>'effect'<>'archived_stock' or r->>'archiveId' is null or r->>'adjustmentId' is null then raise exception 'Stock receipt missing'; end if;
 select value into strict rec from public.itech_workspace w,lateral jsonb_array_elements(w.dataset->'inventory') where value->>'recordId'=stock::text;
 if rec->>'quantity'<>'0' or rec->>'archived'<>'true' then raise exception 'Stock was not retired'; end if;
 begin
  perform public.itech_retire_test_record(gen_random_uuid(),'inventory',stock,'Repeated');
  raise exception 'Double retirement allowed' using errcode='XX000';
 exception when unique_violation then null; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from itech_private.test_record_receipt)<>3 or
   (select count(*) from itech_private.inventory_movements_v053 where part='QA-RETIRE')<>3 or
   not exists(select from itech_private.workspace_records where kind='printer' and payload->>'machine'='QA-RETIRE' and retired) then
   raise exception 'Retained evidence missing';
 end if;
end $$;
rollback;
\echo PASS test-record selection, supervisor, unchanged snapshot, dependencies, retry, preserved history, documentary cancellation and audited stock adjustments
