-- Staged migration; review and test in isolation before applying.
create table public.itech_categories (
 id uuid primary key default gen_random_uuid(),
 parent_id uuid references public.itech_categories(id) on delete restrict,
 name text not null check (length(btrim(name)) between 1 and 80),
 description text not null default '' check (length(description)<=300),
 icon text not null default 'folder',
 color text not null default '#547da6' check (color ~ '^#[0-9a-fA-F]{6}$'),
 archived boolean not null default false,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check (parent_id is distinct from id)
);
create unique index itech_categories_unique_name on public.itech_categories(coalesce(parent_id,'00000000-0000-0000-0000-000000000000'::uuid),lower(btrim(name)));
alter table public.itech_categories enable row level security;
revoke all on public.itech_categories from anon, authenticated;
grant select on public.itech_categories to authenticated;
create policy category_member_read on public.itech_categories for select to authenticated using (exists(select 1 from public.itech_members m where m.user_id=(select auth.uid()) and m.active));
-- Writes intentionally disabled until transactional mutation RPC, cycle checks,
-- audit trail and stable stock associations are implemented and tested.
