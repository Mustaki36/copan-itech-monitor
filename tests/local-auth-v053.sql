create table public.itech_members(user_id uuid primary key references auth.users(id),display_name text,active boolean not null default true);
alter table public.itech_members enable row level security;
insert into public.itech_members select user_id,'QA authorized',true from public.qa_members;
grant usage on schema itech_private to authenticated;
\ir ../supabase/migrations/20261209_itech_inventory_movements_v053.sql
