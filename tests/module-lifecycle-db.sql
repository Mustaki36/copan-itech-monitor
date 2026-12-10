\set ON_ERROR_STOP on
create schema if not exists itech_private;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $$;
\ir ../db/module-lifecycle-candidate.sql
begin;
do $$
declare m uuid; failed boolean;
begin
 insert into itech_private.module_asset_candidate(part,serial) values('QA-SP','QA-SERIAL') returning module_id into m;
 insert into itech_private.module_installation_candidate(cycle_id,module_id,printer,ris_at_event,installed_at) values(gen_random_uuid(),m,'QA-PR','QA-RIS',now());
 failed:=false;
 begin insert into itech_private.module_installation_candidate(cycle_id,module_id,printer,ris_at_event,installed_at) values(gen_random_uuid(),m,'QA-PR2','QA-RIS2',now()); exception when unique_violation then failed:=true; end;
 if not failed then raise exception 'duplicate active installation accepted'; end if;
 failed:=false;
 begin insert into itech_private.module_asset_candidate(part,serial) values('QA-SP','QA-SERIAL'); exception when unique_violation then failed:=true; end;
 if not failed then raise exception 'duplicate serial accepted'; end if;
 failed:=false;
 begin insert into itech_private.replacement_cancellation_candidate(replacement_id,operation_id,kind,reason,actor) values(gen_random_uuid(),gen_random_uuid(),'physical_return','QA',gen_random_uuid()); exception when check_violation then failed:=true; end;
 if not failed then raise exception 'missing return reference accepted'; end if;
 if has_table_privilege('authenticated','itech_private.module_asset_candidate','INSERT') or has_table_privilege('anon','itech_private.module_asset_candidate','SELECT') then raise exception 'unexpected direct grant'; end if;
end $$;
rollback;
\echo PASS isolated lifecycle constraints and direct access restrictions
