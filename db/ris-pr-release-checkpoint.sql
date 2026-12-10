-- First part of the v0.02.3 deployment transaction. Keep this private after rollback.
lock table public.itech_workspace in share row exclusive mode;
create schema itech_backup_0023;
revoke all on schema itech_backup_0023 from public,anon,authenticated;
create table itech_backup_0023.workspace as
  select * from public.itech_workspace where id='main';
create table itech_backup_0023.function_preimages as
  select oid::regprocedure::text as signature, pg_get_functiondef(oid) as ddl, proacl from pg_proc
  where oid in ('itech_private.module_replace(uuid,jsonb,text,timestamptz,uuid)'::regprocedure,
                'itech_private.inventory_apply_v053(uuid,jsonb)'::regprocedure);
alter table itech_backup_0023.workspace enable row level security;
alter table itech_backup_0023.function_preimages enable row level security;
revoke all on all tables in schema itech_backup_0023 from public,anon,authenticated;
do $check$ begin
  if (select count(*) from itech_backup_0023.workspace)<>1
    or (select count(*) from itech_backup_0023.function_preimages)<>2
  then raise exception 'Incomplete migration checkpoint'; end if;
  if exists(select from pg_roles where rolname='service_role') then
    execute 'revoke all on schema itech_backup_0023 from service_role';
    execute 'revoke all on all tables in schema itech_backup_0023 from service_role';
  end if;
end $check$;
