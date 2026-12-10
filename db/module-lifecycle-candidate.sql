-- Candidate only. Apply in disposable QA, not the connected production database.
begin;
create table itech_private.module_asset_candidate (
 module_id uuid primary key default gen_random_uuid(),
 part text not null check (length(btrim(part)) between 1 and 200),
 serial text not null check (length(btrim(serial)) between 1 and 200),
 created_at timestamptz not null default now(),
 unique(part,serial)
);
create table itech_private.module_installation_candidate (
 cycle_id uuid primary key,
 module_id uuid not null references itech_private.module_asset_candidate(module_id),
 printer text not null check (length(btrim(printer))>0),
 ris_at_event text not null check (length(btrim(ris_at_event))>0),
 installed_at timestamptz not null,
 ended_at timestamptz,
 check (ended_at is null or ended_at>=installed_at)
);
create unique index module_one_active_candidate on itech_private.module_installation_candidate(module_id) where ended_at is null;
create table itech_private.replacement_cancellation_candidate (
 replacement_id uuid primary key,
 operation_id uuid not null unique,
 kind text not null check(kind in ('documentary','physical_return')),
 reason text not null check(length(btrim(reason)) between 1 and 300),
 reference text,
 actor uuid not null,
 created_at timestamptz not null default now(),
 check(kind<>'physical_return' or nullif(btrim(reference),'') is not null)
);
alter table itech_private.module_asset_candidate enable row level security;
alter table itech_private.module_installation_candidate enable row level security;
alter table itech_private.replacement_cancellation_candidate enable row level security;
revoke all on itech_private.module_asset_candidate,itech_private.module_installation_candidate,itech_private.replacement_cancellation_candidate from public,anon,authenticated;
commit;
-- No RPC exposed: server-side membership, canonical PR/SP validation, atomic stock
-- reversal and immutable cancellation semantics must be implemented and tested first.
