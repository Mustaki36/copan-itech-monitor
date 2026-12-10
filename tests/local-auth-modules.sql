\set ON_ERROR_STOP on
-- Loaded only into the temporary Supabase stack started by local-auth.yml.
-- Match the inventory implementation used by the existing web application.
begin;
\ir ../db/category-management.sql
\ir ../db/storage-locations.sql
\ir ../db/storage-inventory-integration.sql
commit;
-- Fixture from the prior release, when the signed-in inventory API recorded a
-- replacement before the link between its cycle and its physical serial existed.
begin;
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='qa0@example.test'),true);
set local role authenticated;
do $fixture$
declare stock jsonb;
begin
  stock:=public.itech_inventory_apply(gen_random_uuid(), jsonb_build_object(
    'action','new','part','QA-SERIAL-RPC','location','QA bench','quantity',3,'reason','QA apertura'));
  perform public.itech_inventory_apply(gen_random_uuid(), jsonb_build_object(
    'action','replacement','recordId',stock#>>'{balances,0,stockId}','reason','QA histórico',
    'replacement',jsonb_build_object('equipment','QA-PR-001','old','QA anterior','new','QA histórico','tech','QA','installedOn','2025-12-01')));
end $fixture$;
commit;
\ir ../db/module-lifecycle-candidate.sql
\ir ../db/module-cancellation-rpc-candidate.sql
\ir ../db/module-identity-rpc-candidate.sql
\ir ../db/module-rpc.sql
\ir ../db/printer-archive.sql
\ir ../db/test-record-cleanup.sql
insert into itech_private.lifecycle_supervisor_candidate(user_id)
select id from auth.users where email = 'qa0@example.test';
-- Mark one unused test printer for controlled retirement in this disposable stack.
begin;
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='qa0@example.test'),true);
update public.itech_workspace set
  dataset=jsonb_set(dataset,'{printer}',(dataset->'printer')||jsonb_build_array(
    jsonb_build_object('machine','QA-RETIRE-AUTH','ris','QA-UNUSED','date','2026-01-01T12:00:00Z'))),
  revision=revision+1,updated_by=auth.uid(),updated_at=clock_timestamp()
where id='main';
insert into itech_private.test_record_manifest(kind,record_id,snapshot,approval_ref)
select kind,record_id,payload,'QA-authenticated-retirement'
from itech_private.workspace_records
where workspace_id='main' and kind='printer' and payload->>'machine'='QA-RETIRE-AUTH' and not retired;
commit;
notify pgrst, 'reload schema';
