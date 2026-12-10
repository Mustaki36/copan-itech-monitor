-- One private, immutable-by-application checkpoint before AUD-001 data changes.
-- Execute once on the approved i-TECH destination. No auth credentials are copied.
begin isolation level repeatable read;
create schema itech_backup_0022;
revoke all on schema itech_backup_0022 from public, anon, authenticated, service_role;
create table itech_backup_0022.manifest (
  source_schema text not null, source_table text primary key, captured_at timestamptz not null default now(),
  row_count bigint not null, content_md5 text not null
);
do $capture$
declare
  rel regclass;
  ns text;
  tbl text;
  rows_copied bigint;
  digest text;
begin
  foreach rel in array array[
    'public.itech_workspace'::regclass, 'itech_private.workspace_records'::regclass,
    'itech_private.inventory_operations_v053'::regclass, 'itech_private.inventory_movements_v053'::regclass,
    'itech_private.module_asset_candidate'::regclass, 'itech_private.module_installation_candidate'::regclass,
    'itech_private.module_replacement_request'::regclass, 'itech_private.replacement_cancellation_candidate'::regclass
  ] loop
    select n.nspname, c.relname into strict ns,tbl from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.oid=rel;
    execute format('create table itech_backup_0022.%I as table %I.%I',tbl,ns,tbl);
    execute format('select count(*), md5(coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t))::text,''[]'')) from itech_backup_0022.%I t',tbl)
      into rows_copied,digest;
    insert into itech_backup_0022.manifest(source_schema,source_table,row_count,content_md5) values(ns,tbl,rows_copied,digest);
  end loop;
end
$capture$;
create table itech_backup_0022.function_definitions as
select n.nspname, p.proname, p.oid::regprocedure::text as signature, pg_get_functiondef(p.oid) as ddl, p.proacl
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where p.prokind='f' and (n.nspname='itech_private' or (n.nspname='public' and left(p.proname,6)='itech_'));
create table itech_backup_0022.workspace_triggers as
select tgname,pg_get_triggerdef(oid) as ddl,tgenabled from pg_trigger
where tgrelid='public.itech_workspace'::regclass and not tgisinternal;
revoke all on all tables in schema itech_backup_0022 from public, anon, authenticated, service_role;
commit;
