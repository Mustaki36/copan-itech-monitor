\set ON_ERROR_STOP on
-- Requires ris-pr-pm-fixture.sql and the release migration on disposable PostgreSQL.
do $$ begin
  if current_database()<>'module_release_qa' or not exists(select from public.itech_members where display_name='QA supervisor') then
    raise exception 'Requires the isolated module_release_qa fixture'; end if;
  if not exists(select from public.pm_orders where id='aa000000-0000-4000-8000-000000000002'
    and ris_at_start is null and printer_id_at_start is null and ris_at_close is null and printer_id_at_close is null)
    or not exists(select from public.pm_results where evidence='qa-legacy' and ris_at_event is null and printer_id_at_event is null)
    or not exists(select from public.pm_result_history where evidence='qa-legacy' and ris_at_event is null and printer_id_at_event is null)
    or not exists(select from public.pm_audit where detail->>'id'='aa000000-0000-4000-8000-000000000002'
      and ris_at_event is null and printer_id_at_event is null)
    then raise exception 'Migration rewrote facts about a legacy PM intervention'; end if;
end $$;
create function pg_temp.catalog(request jsonb) returns jsonb language sql as $$
  select public.itech_catalog_apply(gen_random_uuid(),revision,request) from public.itech_workspace where id='main'
$$;
set role authenticated;
set request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select pg_temp.catalog(jsonb_build_object('action','pr_create','code','PR-87001','model','QA-PM',
  'typeId',(select t->>'recordId' from jsonb_array_elements(public.itech_catalog_state()->'prTypes') t
    where t->>'label'='Equipo' and not (t->>'isPrinter')::boolean)))->>'id' as pm_pr \gset
select pg_temp.catalog('{"action":"ris_create","code":"87001"}')->>'id' as ris_a \gset
select pg_temp.catalog('{"action":"ris_create","code":"87002"}')->>'id' as ris_b \gset
select pg_temp.catalog('{"action":"ris_create","code":"87003"}')->>'id' as ris_c \gset
select pg_temp.catalog(jsonb_build_object('action','assign','id',:'pm_pr','risId',:'ris_a'));
reset role;
insert into public.pm_plans(id,ris,pr,code,revision,status) values
 ('aa000000-0000-4000-8000-000000000011','87001','PR-87001','QAPM',1,'approved'),
 ('aa000000-0000-4000-8000-000000000012','87001','PR-UNKNOWN-QA','QA-UNKNOWN',1,'approved');
insert into public.pm_checklist values('aa000000-0000-4000-8000-000000000021','aa000000-0000-4000-8000-000000000011'),
  ('aa000000-0000-4000-8000-000000000022','aa000000-0000-4000-8000-000000000012');
insert into public.pm_documents values('QA-SOP','1','approved','qa-pm.pdf');
insert into storage.objects values('pm-private','qa-pm.pdf');
insert into public.pm_plan_sop values('aa000000-0000-4000-8000-000000000011','QA-SOP','1'),
 ('aa000000-0000-4000-8000-000000000012','QA-SOP','1');
set role authenticated;
select public.pm_action('assign',jsonb_build_object('id',id,'due',current_date,'technician','22222222-2222-4222-8222-222222222222'))
from public.pm_plans where code in ('QAPM','QA-UNKNOWN');
select id as work_order from public.pm_orders where plan_id='aa000000-0000-4000-8000-000000000011' \gset
select id as unknown_order from public.pm_orders where plan_id='aa000000-0000-4000-8000-000000000012' \gset
select pg_temp.catalog(jsonb_build_object('action','assign','id',:'pm_pr','risId',:'ris_b'));
reset role;
insert into public.pm_sop_ack values(:'work_order','22222222-2222-4222-8222-222222222222','QA-SOP','1'),
 (:'unknown_order','22222222-2222-4222-8222-222222222222','QA-SOP','1');
set role authenticated;
set request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
select public.pm_action('start',jsonb_build_object('id',:'work_order'));
select public.pm_action('start',jsonb_build_object('id',:'unknown_order'));
select public.pm_action('inspect',jsonb_build_object('id',:'work_order','task','aa000000-0000-4000-8000-000000000021',
  'result','FAIL','evidence','qa-reading-before-correction'));
select public.pm_action('inspect',jsonb_build_object('id',:'unknown_order','task','aa000000-0000-4000-8000-000000000022',
  'result','PASS','evidence','qa-unverified'));
set request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select pg_temp.catalog(jsonb_build_object('action','assign','id',:'pm_pr','risId',:'ris_c'));
set request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
select public.pm_action('inspect',jsonb_build_object('id',:'work_order','task','aa000000-0000-4000-8000-000000000021',
  'result','PASS','evidence','qa-correction-at-destination'));
select public.pm_action('review',jsonb_build_object('id',:'work_order'));
set request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select public.pm_action('close',jsonb_build_object('id',:'work_order'));
select set_config('qa.pm_pr',:'pm_pr',false),set_config('qa.order',:'work_order',false);
do $$ declare p uuid:=current_setting('qa.pm_pr')::uuid; o uuid:=current_setting('qa.order')::uuid;
begin
  if not exists(select from jsonb_array_elements(public.itech_catalog_state()->'prs') pr where pr->>'recordId'=p::text and pr->>'isPrinter'='false')
    or exists(select from jsonb_array_elements(public.itech_catalog_state()->'printers') pr where pr->>'recordId'=p::text)
    then raise exception 'PM fixture requires a non-printer PR'; end if;
  if not exists(select from public.pm_plans where code='QAPM' and ris='87001')
     or not exists(select from public.pm_orders where id=o and status='closed' and ris_at_start='87002'
       and printer_id_at_start=p and ris_at_close='87003' and printer_id_at_close=p) then
    raise exception 'Incorrect planned, start, or closing RIS'; end if;
  if not exists(select from public.pm_result_history where order_id=o and result='FAIL' and ris_at_event='87002' and printer_id_at_event=p)
     or not exists(select from public.pm_result_history where order_id=o and result='PASS' and ris_at_event='87003' and printer_id_at_event=p)
     or not exists(select from public.pm_results where order_id=o and result='PASS' and ris_at_event='87003' and printer_id_at_event=p) then
    raise exception 'Movement rewrote inspection or correction snapshots'; end if;
  if (select count(*) from public.pm_audit where detail->>'id'=o::text and action='inspect' and printer_id_at_event=p
     and ((detail->>'result'='FAIL' and ris_at_event='87002') or (detail->>'result'='PASS' and ris_at_event='87003')))<>2 then
    raise exception 'Inspection audit disagrees with the immutable result history'; end if;
  if not exists(select from public.pm_results where evidence='qa-unverified' and ris_at_event is null and printer_id_at_event is null) then
    raise exception 'Invented identity or location for an unregistered historical PR'; end if;
end $$;
reset role;
\echo PASS operational PM RPC: plan at A, start and inspection at B, correction and close at C, persistent result history, distinct supervisor/technician, legacy and unknown facts retained
\ir ris-pr-pm-report.sql
