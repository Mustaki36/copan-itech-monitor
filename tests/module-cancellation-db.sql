\set ON_ERROR_STOP on
-- Run only in a fresh disposable database. Inventory RPC is a contract double.
create schema auth;
create schema itech_private;
create function auth.uid() returns uuid language sql as $$ select nullif(current_setting('qa.actor',true),'')::uuid $$;
create table public.itech_members(user_id uuid primary key,active boolean);
create table public.itech_workspace(id text primary key,dataset jsonb);
create table public.qa_returns(operation_id uuid primary key);
create function public.itech_inventory_apply(p_operation_id uuid,p_request jsonb) returns jsonb language plpgsql as $$
begin
 if p_request->>'action'<>'reverse' then raise exception 'unexpected action'; end if;
 insert into public.qa_returns values(p_operation_id);
 return jsonb_build_object('operationId',p_operation_id);
end $$;
\ir ../db/module-lifecycle-candidate.sql
\ir ../db/module-cancellation-rpc-candidate.sql
\ir ../db/module-identity-rpc-candidate.sql
begin;
insert into public.itech_members values('00000000-0000-4000-8000-000000000001',true);
insert into public.itech_workspace values('main','{"replacement":[{"recordId":"00000000-0000-4000-8000-000000000002","inventoryOperationId":"00000000-0000-4000-8000-000000000003","stockPart":"QA-SP","equipment":"QA-PR","risAtEvent":"QA-RIS","installedOn":"2026-01-01"},{"recordId":"00000000-0000-4000-8000-000000000004","inventoryOperationId":"00000000-0000-4000-8000-000000000005"}]}');
do $$
declare a uuid:='00000000-0000-4000-8000-000000000002'; b uuid:='00000000-0000-4000-8000-000000000004'; op uuid:=gen_random_uuid(); op2 uuid:=gen_random_uuid(); r jsonb; m uuid;
begin
 begin perform itech_private.cancel_replacement_candidate(a,op,'documentary','QA',null); raise exception 'unauthorized accepted'; exception when insufficient_privilege then null; end;
 perform set_config('qa.actor','00000000-0000-4000-8000-000000000001',true);
 begin perform itech_private.cancel_replacement_candidate(a,op,'documentary','QA',null); raise exception 'ordinary member accepted'; exception when insufficient_privilege then null; end;
 insert into itech_private.lifecycle_supervisor_candidate values('00000000-0000-4000-8000-000000000001');
 m:=itech_private.link_module_candidate(a,'QA-SERIAL','2026-01-01T12:00:00Z');
 if m is distinct from itech_private.link_module_candidate(a,'QA-SERIAL','2026-01-01T12:00:00Z') then raise exception 'identity retry mismatch'; end if;
 r:=itech_private.cancel_replacement_candidate(a,op,'documentary','QA',null);
 if (select count(*) from public.qa_returns)<>0 then raise exception 'documentary altered stock'; end if;
 r:=itech_private.cancel_replacement_candidate(a,op,'documentary','QA',null);
 if r->>'duplicate'<>'true' then raise exception 'retry not idempotent'; end if;
 r:=itech_private.cancel_replacement_candidate(b,op2,'physical_return','QA','RETURN-1');
 if (select count(*) from public.qa_returns)<>1 then raise exception 'return missing'; end if;
 r:=itech_private.cancel_replacement_candidate(b,op2,'physical_return','QA','RETURN-1');
 if (select count(*) from public.qa_returns)<>1 then raise exception 'duplicate return'; end if;
 if has_function_privilege('authenticated','itech_private.cancel_replacement_candidate(uuid,uuid,text,text,text)','EXECUTE') then raise exception 'candidate exposed'; end if;
end $$;
rollback;
\echo PASS cancellation contract double (not real inventory integration)
