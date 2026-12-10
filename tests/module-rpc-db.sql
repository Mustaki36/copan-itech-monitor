\set ON_ERROR_STOP on
-- Fresh disposable database. Only the platform's session claims and membership are fixtures.
begin;
do $$ begin
  if not exists(select from pg_roles where rolname='anon') then create role anon; end if;
  if not exists(select from pg_roles where rolname='authenticated') then create role authenticated; end if;
end $$;
create schema auth;
create schema itech_private;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth,itech_private to authenticated;
create publication supabase_realtime;
create table public.itech_members(user_id uuid primary key, display_name text, role text, active boolean);
grant select on public.itech_members to authenticated;
insert into public.itech_members values
  ('11111111-1111-4111-8111-111111111111','QA supervisor','member',true),
  ('22222222-2222-4222-8222-222222222222','QA member','member',true),
  ('33333333-3333-4333-8333-333333333333','QA inactive','member',false);
create table public.itech_workspace(id text primary key,dataset jsonb not null,revision bigint not null,updated_at timestamptz,updated_by uuid);
grant select,update on public.itech_workspace to authenticated;
alter table public.itech_workspace enable row level security;
create policy member_workspace on public.itech_workspace to authenticated using
  (exists(select from public.itech_members where user_id=auth.uid() and active));
insert into public.itech_workspace values('main','{
  "printer":[{"machine":"QA-PR-1","ris":"QA-RIS-1"},{"machine":"QA-PR-2","ris":"QA-RIS-2"}],
  "inventory":[{"part":"QA-MODULE","location":"QA shelf","quantity":"6"}],
  "inspection":[{"equipment":"QA-PR-1","remaining":"90","date":"1999-12-30T18:00:00Z"}],
  "replacement":[{"equipment":"QA-PR-1","old":"Historic","new":"Legacy","tech":"QA","stockPart":"QA-MODULE","risAtEvent":"QA-OLD-RIS","installedOn":"2000-01-01","date":"2000-01-01T00:00:00Z"}]
}',0,now(),null);
\ir ../supabase/migrations/20261209_itech_records_realtime.sql
\ir ../supabase/migrations/20261209_itech_inventory_movements_v053.sql
\ir ../db/category-management.sql
\ir ../db/category-mutations.sql
\ir ../db/category-inventory-integration.sql
\ir ../db/storage-locations.sql
\ir ../db/storage-mutations.sql
\ir ../db/storage-inventory-integration.sql
-- A real replacement created by the previous public API remains identifiable after upgrading.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select public.itech_inventory_apply('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',jsonb_build_object(
  'action','replacement','reason','QA prior deployment','recordId',dataset#>>'{inventory,0,recordId}',
  'replacement',jsonb_build_object('equipment','QA-PR-2','old','Used','new','Legacy model','tech','QA','installedOn','2001-01-01')))
from public.itech_workspace where id='main';
commit;
\ir ../db/module-lifecycle-candidate.sql
\ir ../db/module-cancellation-rpc-candidate.sql
\ir ../db/module-identity-rpc-candidate.sql
\ir ../db/module-rpc.sql

-- Supervisor assignment happens through the private database administration path.
insert into itech_private.lifecycle_supervisor_candidate values('11111111-1111-4111-8111-111111111111');
set role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false);
do $$ begin
  begin
    perform public.itech_module_state();
    raise exception 'Inactive member could read module state' using errcode='XX000';
  exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $$ begin
  if (public.itech_module_state()->>'canManage')::boolean is distinct from false then
    raise exception 'Incorrect member capabilities';
  end if;
  begin
    perform public.itech_module_cancel(gen_random_uuid(),gen_random_uuid(),'documentary','QA',null);
    raise exception 'Ordinary member could cancel' using errcode='XX000';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare proc regprocedure; begin
  for proc in select oid::regprocedure from pg_proc where pronamespace='public'::regnamespace and proname like 'itech_module_%' loop
    if has_function_privilege('anon',proc,'execute') then raise exception 'Unexpected anonymous execute on %',proc; end if;
  end loop;
  if has_table_privilege('authenticated','itech_private.lifecycle_supervisor_candidate','insert')
    or has_table_privilege('authenticated','itech_private.module_installation_candidate','update')
    or has_table_privilege('authenticated','itech_private.replacement_cancellation_candidate','delete')
  then raise exception 'Direct lifecycle mutation privilege'; end if;
end $$;
\echo PASS role and membership restrictions

create function pg_temp.request_for(pr text, installed_on text) returns jsonb language sql as $$
  select jsonb_build_object('action','replacement','reason','QA installation','recordId',dataset#>>'{inventory,0,recordId}',
    'replacement',jsonb_build_object('equipment',pr,'old','Used','new','New','tech','QA','installedOn',installed_on))
    from public.itech_workspace where id='main'
$$;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
do $test$
declare
  op uuid:=gen_random_uuid(); cancel_op uuid:=gen_random_uuid(); cycle uuid; first_cycle uuid;
  req jsonb:=pg_temp.request_for('QA-PR-1','2025-01-01');
  legacy uuid; historical_asset uuid; before_link_revision bigint; reading jsonb;
  placed timestamptz:='2025-01-01 12:00-04'; r jsonb; state jsonb; snapshot jsonb;
begin
  if public.itech_module_state()->>'canManage' is distinct from 'true' then raise exception 'Missing supervisor capability'; end if;
  select (x->>'cycleId')::uuid into strict legacy from jsonb_array_elements(public.itech_module_state()->'cycles') x
    where x->>'printer'='QA-PR-1' and x->>'part'='QA-MODULE' and x->>'status'='unverified';
  r:=public.itech_module_link(legacy,'QA-LEGACY-SERIAL','2000-01-01 12:00-04');
  if r->>'moduleId' is null then raise exception 'Missing physical identity for legacy replacement'; end if;
  r:=public.itech_module_link(legacy,'QA-LEGACY-SERIAL','2000-01-01 12:00-04');
  if r->>'duplicate' is distinct from 'true' then raise exception 'Legacy identity retry mismatch'; end if;
  perform public.itech_module_end(legacy,'2000-01-02 12:00-04');
  select (row_data->>'recordId')::uuid into strict legacy from public.itech_workspace w,
    lateral jsonb_array_elements(w.dataset->'replacement') row_data where row_data->>'inventoryOperationId'='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  select revision into strict before_link_revision from public.itech_workspace where id='main';
  r:=public.itech_module_link(legacy,'QA-SERIAL-A','2001-01-01 12:00-04');
  historical_asset:=(r->>'moduleId')::uuid;
  if historical_asset is null then raise exception 'Historical identity missing'; end if;
  r:=public.itech_module_link(legacy,'QA-SERIAL-A','2001-01-01 12:00-04');
  if (r->>'moduleId')::uuid is distinct from historical_asset or r->>'duplicate' is distinct from 'true'
    or (select revision from public.itech_workspace where id='main') is distinct from before_link_revision+1 then
    raise exception 'Historical retry changed identity or revision';
  end if;
  perform public.itech_module_end(legacy,'2001-01-02 12:00-04');
  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  begin
    perform public.itech_inventory_apply(gen_random_uuid(),pg_temp.request_for('QA-PR-2','2025-01-01'));
    raise exception 'Untracked replacement accepted on an unoccupied PR' using errcode='XX000';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  r:=public.itech_module_replace(op,req,'QA-SERIAL-A',placed,null);
  first_cycle:=(r->>'replacementId')::uuid;
  if first_cycle is null or (r->>'moduleId')::uuid is distinct from historical_asset or (r#>>'{balances,0,after}')::int is distinct from 4 then
    raise exception 'Installation and real stock decrement mismatch: %',r;
  end if;
  r:=public.itech_module_replace(op,req,'QA-SERIAL-A',placed,null);
  if r->>'duplicate' is distinct from 'true' or r->>'replacementId' is distinct from first_cycle::text then raise exception 'Retry lost identity'; end if;
  select dataset into snapshot from public.itech_workspace where id='main';
  begin
    perform public.itech_module_replace(op,req,'DIFFERENT-SERIAL',placed,null);
    raise exception 'Changed serial accepted on retry' using errcode='XX000';
  exception when raise_exception or unique_violation or invalid_parameter_value then null; end;
  -- The inventory operation can succeed before the identity conflict. Both must roll back together.
  begin
    perform public.itech_module_replace(gen_random_uuid(),pg_temp.request_for('QA-PR-2','2025-01-01'),'QA-SERIAL-A',placed,null);
    raise exception 'Serial already installed on another PR was accepted' using errcode='XX000';
  exception when unique_violation or raise_exception or invalid_parameter_value or check_violation then null; end;
  if (select dataset from public.itech_workspace where id='main') is distinct from snapshot then raise exception 'Partial installation survived rollback'; end if;
  select x into state from jsonb_array_elements(public.itech_module_state()->'cycles') x where x->>'cycleId'=first_cycle::text;
  if state->>'status' is distinct from 'installed' or state->>'serial' is distinct from 'QA-SERIAL-A'
    or state->>'part' is distinct from 'QA-MODULE' or state->>'risAtEvent' is distinct from 'QA-RIS-1' then raise exception 'Installed projection mismatch: %',state; end if;

  reading:=jsonb_build_object('equipment','QA-PR-1','moduleId',state->>'moduleId','moduleCycleId',first_cycle,'remaining','80','risAtEvent','QA-RIS-1','moduleSerial','QA-SERIAL-A',
    'date','2025-01-01T18:00:00Z');
  begin
    update public.itech_workspace set revision=revision+1,updated_by=auth.uid(),
      dataset=jsonb_set(dataset,'{inspection}',(dataset->'inspection')||jsonb_build_array(reading||'{"remaining":"101"}')) where id='main';
    raise exception 'Out-of-range remaining life accepted' using errcode='XX000';
  exception when check_violation then null; end;
  update public.itech_workspace set revision=revision+1,updated_by=auth.uid(),
    dataset=jsonb_set(dataset,'{inspection}',(dataset->'inspection')||jsonb_build_array(reading)) where id='main';
  if not exists(select from public.itech_workspace w, lateral jsonb_array_elements(w.dataset->'inspection') x
      where x->>'remaining'='90' and x->>'date'='1999-12-30T18:00:00Z' and not x ? 'moduleId') then
    raise exception 'Older inspection without identity lost'; end if;
  begin
    update public.itech_workspace set revision=revision+1,updated_by=auth.uid(),
      dataset=jsonb_set(dataset,'{inspection,1,remaining}','"50"') where id='main';
    raise exception 'Traced reading changed after submission' using errcode='XX000';
  exception when check_violation then null; end;
  begin
    update public.itech_workspace set revision=revision+1,updated_by=auth.uid(),
      dataset=jsonb_set(dataset,'{inspection}',(dataset->'inspection')||
        jsonb_build_array(jsonb_build_object('equipment','QA-PR-1','remaining','75','date','2025-01-01T20:00:00Z'))) where id='main';
    raise exception 'New untracked reading for an active serial accepted' using errcode='XX000';
  exception when check_violation then null; end;
  begin
    perform public.itech_module_end(first_cycle,'2025-01-01 13:00-04');
    raise exception 'End before linked inspection accepted' using errcode='XX000';
  exception when raise_exception or check_violation then null; end;

  req:=pg_temp.request_for('QA-PR-1','2025-01-02');
  r:=public.itech_module_replace(gen_random_uuid(),req,'QA-SERIAL-B','2025-01-02 12:00-04',first_cycle);
  cycle:=(r->>'replacementId')::uuid;
  select x into state from jsonb_array_elements(public.itech_module_state()->'cycles') x where x->>'cycleId'=first_cycle::text;
  if state->>'status' is distinct from 'ended' or (state->>'endedAt')::timestamptz is distinct from '2025-01-02 12:00-04'::timestamptz then raise exception 'Previous cycle did not close at replacement: %',state; end if;

  perform public.itech_module_end(cycle,'2025-01-03 12:00-04');
  perform public.itech_module_end(cycle,'2025-01-03 12:00-04');
  r:=public.itech_module_cancel(cycle,cancel_op,'documentary','QA documentation',null);
  r:=public.itech_module_cancel(cycle,cancel_op,'documentary','QA documentation',null);
  if r->>'duplicate' is distinct from 'true' then raise exception 'Duplicate cancellation not identified'; end if;
  if (select dataset#>>'{inventory,0,quantity}' from public.itech_workspace where id='main') is distinct from '3' then raise exception 'Documentary cancellation changed stock'; end if;
  req:=pg_temp.request_for('QA-PR-2','2025-01-05');
  r:=public.itech_module_replace('44444444-4444-4444-8444-444444444444',req,'QA-SERIAL-A','2025-01-05 12:00-04',null);
  if r#>>'{balances,0,after}' is distinct from '2' then raise exception 'Reinstallation stock mismatch'; end if;
  begin
    perform public.itech_module_cancel(first_cycle,gen_random_uuid(),'physical_return','QA','QA-OLD-CYCLE');
    raise exception 'Old cycle returned a unit that has since been reinstalled' using errcode='XX000';
  exception when raise_exception or check_violation then null; end;
  begin
    perform public.itech_module_cancel((r->>'replacementId')::uuid,gen_random_uuid(),'physical_return','QA','');
    raise exception 'Physical return accepted without a receipt' using errcode='XX000';
  exception when raise_exception or check_violation then null; end;
  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  begin
    perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','reverse',
      'reverseOf','44444444-4444-4444-8444-444444444444','reference','QA-RECEIPT','reason','QA'));
    raise exception 'Replacement return outside authorized cancellation accepted' using errcode='XX000';
  exception when insufficient_privilege then null; end;
end $test$;
reset role;
do $$ begin
  if (select count(*) from itech_private.module_asset_candidate where serial='QA-SERIAL-A')<>1 then raise exception 'Physical identity changed on reinstall'; end if;
  if (select count(*) from itech_private.inventory_movements_v053)<>5 then raise exception 'Unexpected ledger movement'; end if;
  if (select count(*) from itech_private.workspace_records where kind='replacement' and not retired)<>5 then raise exception 'Missing durable replacement'; end if;
end $$;
\echo PASS atomic installation, idempotency, close, reinstallation, documentary cancellation and historical persistence

-- Exercise a real ledger rejection after cancellation has provisionally closed the installation.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ declare cycle uuid; item jsonb; expected_state jsonb; before_revision bigint; begin
  select (x->>'cycleId')::uuid into strict cycle from jsonb_array_elements(public.itech_module_state()->'cycles') x
    where x->>'serial'='QA-SERIAL-A' and x->>'status'='installed';
  select dataset#>'{inventory,0}' into strict item from public.itech_workspace where id='main';
  perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object(
    'action','adjust','recordId',item->>'recordId','expected',item->>'quantity','quantity',2147483647,'reason','QA upper limit'));
  select public.itech_module_state(),revision into expected_state,before_revision from public.itech_workspace where id='main';
  begin
    perform public.itech_module_cancel(cycle,gen_random_uuid(),'physical_return','QA failed return','QA-OVERFLOW');
    raise exception 'Overflowing physical return accepted' using errcode='XX000';
  exception when raise_exception then
    if sqlerrm<>'La cantidad resultante excede el rango permitido' then raise; end if;
  end;
  if public.itech_module_state() is distinct from expected_state or not exists(
    select from public.itech_workspace where id='main' and revision=before_revision
      and dataset#>>'{inventory,0,quantity}'='2147483647') then
    raise exception 'Rejected return retained cancellation, close or stock changes';
  end if;
end $$;
rollback;
\echo PASS failed inventory return rolled back cancellation, cycle closure and workspace revision
