-- Local QA only: minimal prerequisites for the actual repository migration.
create schema itech_private;
create table public.itech_workspace(id text primary key,dataset jsonb not null,revision bigint not null,updated_at timestamptz default now(),updated_by uuid);
alter table public.itech_workspace enable row level security;
grant select,update on public.itech_workspace to authenticated;
create policy qa_read on public.itech_workspace for select to authenticated using (exists(select 1 from public.qa_members where user_id=auth.uid()));
create policy qa_write on public.itech_workspace for update to authenticated using (exists(select 1 from public.qa_members where user_id=auth.uid())) with check (exists(select 1 from public.qa_members where user_id=auth.uid()));
insert into public.itech_workspace(id,dataset,revision) values ('main','{"printer":[{"machine":"QA-PR-001","ris":"QA-RIS-001","date":"2026-12-09T00:00:00Z"}],"inspection":[],"inventory":[{"part":"QA-OPERATIVE","location":"QA baseline","quantity":"5","date":"2026-12-09T00:00:00Z"}],"replacement":[]}',0);
\ir ../supabase/migrations/20261209_itech_records_realtime.sql
