\set ON_ERROR_STOP on
-- Run after ris-pr-pm-db.sql in the isolated module fixture with real PM transitions.
set role authenticated;
set request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
do $test$
declare r jsonb:=public.itech_pm_execution_report(); e jsonb;
begin
 if (r->>'revision')::bigint is distinct from (select revision from public.itech_workspace where id='main') then
   raise exception 'PM report revision differs from the current workspace'; end if;
 if (select count(*) from jsonb_array_elements(r->'entries') evt where evt->>'plan'='QAPM')<>5 then
   raise exception 'Missing or duplicate PM report events'; end if;
 foreach e in array array[
   '{"pmAction":"start","risAtEvent":"87002"}'::jsonb,
   '{"pmAction":"inspect","pmResult":"FAIL","risAtEvent":"87002"}'::jsonb,
   '{"pmAction":"inspect","pmResult":"PASS","risAtEvent":"87003"}'::jsonb,
   '{"pmAction":"review","risAtEvent":"87003"}'::jsonb,
   '{"pmAction":"close","risAtEvent":"87003"}'::jsonb
 ] loop
   if not exists(select from jsonb_array_elements(r->'entries') evt
      where evt @> (e||'{"plannedRis":"87001","machine":"PR-87001"}'::jsonb)
        and evt->>'printerId' is not null and evt->>'occurred_at' is not null) then
     raise exception 'PM report lacks expected location, permanent identity or timestamp'; end if;
 end loop;
 if not exists(select from jsonb_array_elements(r->'entries') evt where evt->>'pmEvidence'='qa-legacy'
      and evt->>'risAtEvent' is null and evt->>'printerId' is null) then raise exception 'Legacy snapshot was inferred'; end if;
end $test$;
set request.jwt.claim.sub='33333333-3333-4333-8333-333333333333';
do $$ begin
 perform public.itech_pm_execution_report();
 raise exception 'Non-PM member received maintenance report' using errcode='XX000';
exception when insufficient_privilege then null; end $$;
reset role;
do $$ begin
 if has_function_privilege('anon','public.itech_pm_execution_report()','execute') then
   raise exception 'Anonymous access to PM report'; end if;
end $$;
\echo PASS PM report member access, anonymous and non-PM restrictions, five real transitions, legacy nulls and aligned revision
