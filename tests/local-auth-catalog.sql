-- Disposable Supabase only. Match the production columns and row visibility used by the UI.
alter table public.itech_members add column role text not null default 'technician';
create policy qa_read_own_member on public.itech_members for select to authenticated using (user_id=auth.uid());
grant select on public.itech_members to authenticated;
\ir ../db/ris-pr-release.sql
begin;
\ir ../db/pr-types-v024.sql
commit;
notify pgrst, 'reload schema';
