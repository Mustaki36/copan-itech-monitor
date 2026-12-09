-- Candidate migration; review and test before applying to operational database.
-- Existing composite foreign key protects RIS/PR. Require catalog visibility under caller RLS.
create policy pm_component_catalog_guard on public.pm_components as restrictive for insert to authenticated with check (
  length(trim(sp)) > 0 and exists(select 1 from public.itech_stock s where s.part=pm_components.sp)
);
-- No change to inventory, no privilege elevation, no automatic cleanup of existing rows.
