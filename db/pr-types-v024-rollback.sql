-- Pre-use recovery only; invoke with psql -1 -v ON_ERROR_STOP=1.
-- Roll forward instead if assignments, type changes or operational writes followed deployment.
lock table public.itech_workspace in share row exclusive mode;
do $check$
begin
  if not exists(
    select from public.itech_workspace w join itech_private.pr_types_release_checkpoint c on c.workspace_id=w.id
      where w.id='main' and c.revision=w.revision and c.dataset_md5=md5(w.dataset::text)
  ) or exists(select from itech_private.pr_identity where type_id<>'00000000-0000-4000-8000-000000000001')
    or exists(select from itech_private.catalog_operations o
      join itech_private.pr_types_release_checkpoint c on o.base_revision>=c.revision) then
    raise exception 'Actividad posterior: conserva la clasificación y aplica una corrección hacia adelante' using errcode='23514';
  end if;
end $check$;
drop trigger zz_itech_pr_type_events on public.itech_workspace;
drop trigger itech_installation_pr_type on itech_private.module_installation_candidate;
drop function itech_private.guard_pr_type_events(),itech_private.guard_pr_type_installation();
drop function itech_private.catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb);
alter function itech_private.catalog_state_v023() rename to catalog_state;
alter function itech_private.catalog_apply_v023(uuid,bigint,jsonb) rename to catalog_apply;
grant execute on function itech_private.catalog_state(),itech_private.catalog_apply(uuid,bigint,jsonb) to authenticated;
drop index itech_private.pr_assignments_active_ris;
alter table itech_private.pr_identity drop column type_id;
drop table itech_private.pr_types,itech_private.pr_types_release_checkpoint;
notify pgrst,'reload schema';
