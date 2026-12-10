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
drop function if exists public.itech_pm_execution_report();
do $pm$
declare original record; digest text; changed boolean; columns_added text[]; col text;
begin
  for original in select * from itech_backup_0023.pm_manifest order by relation loop
    columns_added:=case when original.relation='pm_orders' then
       array['ris_at_start','printer_id_at_start','ris_at_close','printer_id_at_close']
       else array['ris_at_event','printer_id_at_event'] end;
    execute format('lock table public.%I in share row exclusive mode',original.relation);
    execute format('select md5(coalesce(jsonb_agg(payload order by payload)::text,''[]'')) '
      || 'from (select to_jsonb(t) - $1 as payload from public.%I t) src',
      original.relation) into digest using columns_added;
    execute format('select exists(select from public.%I t cross join lateral unnest($1::text[]) k where to_jsonb(t)->>k is not null)',
      original.relation) into changed using columns_added;
    if changed or digest is distinct from original.row_digest then
      raise exception 'Actividad posterior de PM: conservar órdenes, resultados y evidencia';
    end if;
    execute format('drop trigger %I on public.%I',
      case original.relation when 'pm_orders' then 'itech_pm_order_assignment' else 'itech_pm_event_assignment' end, original.relation);
    foreach col in array columns_added loop execute format('alter table public.%I drop column %I',original.relation,col); end loop;
  end loop;
end $pm$;
drop function itech_private.capture_pm_order_assignment(), itech_private.capture_pm_event_assignment(),
              itech_private.pm_physical_assignment(uuid);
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
