-- Only before any application activity since the deployment checkpoint.
-- Keep the checkpoint and the migrated catalog as private recovery evidence.
begin;
lock table public.itech_workspace in share row exclusive mode;
lock table itech_private.catalog_operations in share row exclusive mode;
do $verify$
begin
  if exists(select from itech_private.catalog_operations) or exists(
    select from itech_private.module_replacement_request where installed_at is not null
  ) or not exists (
    select from public.itech_workspace w join itech_backup_0023.workspace b using(id)
    join itech_private.catalog_baseline c on c.workspace_id=w.id
    where w.id='main' and w.revision=c.revision and w.revision=b.revision
      and w.dataset=b.dataset and md5(w.dataset::text)=c.dataset_md5
  ) then
    raise exception 'Actividad posterior: conservar el catálogo y los movimientos; se requiere recuperación hacia adelante';
  end if;
end $verify$;
drop trigger zzzz_itech_catalog_projection on public.itech_workspace;
drop trigger zzz_itech_event_snapshot on public.itech_workspace;
drop function public.itech_catalog_state(), public.itech_catalog_apply(uuid,bigint,jsonb);
drop function itech_private.catalog_state(), itech_private.catalog_apply(uuid,bigint,jsonb),
              itech_private.guard_catalog_projection(), itech_private.guard_event_snapshot();
do $restore$
declare preimage record;
begin
  for preimage in select * from itech_backup_0023.function_preimages loop
    execute preimage.ddl;
    if not exists(select from pg_proc where oid=preimage.signature::regprocedure
      and proacl is not distinct from preimage.proacl and pg_get_functiondef(oid)=preimage.ddl)
    then raise exception 'RPC recovery or privileges do not match the checkpoint'; end if;
  end loop;
end $restore$;
drop function itech_private.replacement_ris_at(uuid,uuid), itech_private.ris_at_verified_time(uuid,timestamptz),
              itech_private.can_assign_pr(uuid);
alter table itech_private.module_replacement_request drop column installed_at;
alter table itech_private.pr_assignments set schema itech_backup_0023;
alter table itech_private.pr_identity set schema itech_backup_0023;
alter table itech_private.ris_catalog set schema itech_backup_0023;
alter table itech_private.catalog_operations set schema itech_backup_0023;
alter table itech_private.catalog_baseline set schema itech_backup_0023;
notify pgrst,'reload schema';
commit;
