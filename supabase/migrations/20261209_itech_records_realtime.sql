-- v0.5.1: additive per-record persistence, existing workspace retained as compatibility projection.
-- Existing payload fields and order preserved; only stable record IDs and revision are added.
lock table public.itech_workspace in share row exclusive mode;
create table itech_private.workspace_v0500_baseline (
 workspace_id text primary key, dataset jsonb not null, revision bigint not null,
 captured_at timestamptz not null default now()
);
alter table itech_private.workspace_v0500_baseline enable row level security;
revoke all on itech_private.workspace_v0500_baseline from public, anon, authenticated;
insert into itech_private.workspace_v0500_baseline(workspace_id,dataset,revision)
select id,dataset,revision from public.itech_workspace;
create table itech_private.workspace_records (
 workspace_id text not null,
 kind text not null check(kind in ('printer','inspection','inventory','replacement')),
 record_id uuid not null,
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 ordinal integer not null check(ordinal>0),
 record_revision bigint not null,
 retired boolean not null default false,
 changed_at timestamptz not null default now(),
 changed_by uuid,
 primary key(workspace_id,kind,record_id)
);
alter table itech_private.workspace_records enable row level security;
revoke all on itech_private.workspace_records from public, anon, authenticated;
create function itech_private.persist_workspace_records_v051()
returns trigger language plpgsql security definer set search_path=pg_catalog
as $$
declare
 kind_name text; item record; normalized jsonb; all_records jsonb:='{}'::jsonb;
 p jsonb; rid uuid; previous_ids text[]; seen uuid[]; previous_dataset jsonb;
begin
 if tg_table_schema<>'public' or tg_table_name<>'itech_workspace' or tg_op not in ('UPDATE','INSERT') then
  raise exception 'Invalid trigger scope';
 end if;
 if tg_op='UPDATE' then
  if new.id<>old.id or new.revision<>old.revision+1 then raise exception 'Invalid workspace revision'; end if;
  previous_dataset:=old.dataset;
 else previous_dataset:='{}'::jsonb;
 end if;
 if jsonb_typeof(new.dataset) is distinct from 'object' then raise exception 'Invalid dataset'; end if;
 foreach kind_name in array array['printer','inspection','inventory','replacement'] loop
  if jsonb_typeof(new.dataset->kind_name) is distinct from 'array' then raise exception 'Invalid record category'; end if;
  normalized:='[]'::jsonb; seen:=array[]::uuid[];
  for item in select value, ordinality from jsonb_array_elements(new.dataset->kind_name) with ordinality loop
   p:=item.value;
   if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid record'; end if;
   if nullif(p->>'recordId','') is not null then
    rid:=(p->>'recordId')::uuid;
   else
    -- Previous clients omit recordId on edit; recover it by the original immutable creation timestamp.
    select array_agg(x->>'recordId') into previous_ids
    from jsonb_array_elements(coalesce(previous_dataset->kind_name,'[]'::jsonb)) x
    where p->>'date' is not null and x->>'date'=p->>'date' and x ? 'recordId';
    if coalesce(cardinality(previous_ids),0)>1 then raise exception 'Ambiguous legacy record identity; update application'; end if;
    if coalesce(cardinality(previous_ids),0)=1 then rid:=previous_ids[1]::uuid;
    else rid:=gen_random_uuid(); end if;
   end if;
   if rid=any(seen) then raise exception 'Duplicate record identity'; end if;
   seen:=array_append(seen,rid);
   p:=jsonb_set(p,'{recordId}',to_jsonb(rid::text),true);
   normalized:=normalized||jsonb_build_array(p);
   insert into itech_private.workspace_records as wr(workspace_id,kind,record_id,payload,ordinal,record_revision,retired,changed_at,changed_by)
   values(new.id,kind_name,rid,p,item.ordinality::integer,new.revision,false,now(),new.updated_by)
   on conflict(workspace_id,kind,record_id) do update set
    payload=excluded.payload, ordinal=excluded.ordinal, record_revision=excluded.record_revision,
    retired=false, changed_at=excluded.changed_at, changed_by=excluded.changed_by
   where wr.payload is distinct from excluded.payload or wr.ordinal is distinct from excluded.ordinal or wr.retired;
  end loop;
  update itech_private.workspace_records w set retired=true,record_revision=new.revision,changed_at=now(),changed_by=new.updated_by
   where w.workspace_id=new.id and w.kind=kind_name and not w.retired and not(w.record_id=any(seen));
  all_records:=jsonb_set(all_records,array[kind_name],normalized,true);
 end loop;
 -- Keep any other top-level fields from older clients.
 new.dataset:=new.dataset||all_records;
 return new;
end;
$$;
revoke all on function itech_private.persist_workspace_records_v051() from public, anon, authenticated;
create trigger itech_persist_records_v051
before insert or update of dataset on public.itech_workspace
for each row execute function itech_private.persist_workspace_records_v051();
update public.itech_workspace set dataset=dataset,revision=revision+1;
do $$ begin
 if exists(select 1 from itech_private.workspace_v0500_baseline b join public.itech_workspace w on w.id=b.workspace_id
 where b.dataset is distinct from (select jsonb_object_agg(k,case when k in ('printer','inspection','inventory','replacement') then
 coalesce((select jsonb_agg(x.value-'recordId' order by x.ordinality) from jsonb_array_elements(v) with ordinality x),'[]'::jsonb) else v end) from jsonb_each(w.dataset) t(k,v)))
 then raise exception 'Baseline verification failed'; end if;
end $$;
alter publication supabase_realtime add table public.itech_workspace;
