\set ON_ERROR_STOP on
begin;
create role anon;
create role authenticated;
create schema auth;
create schema itech_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table public.itech_members(user_id uuid primary key,display_name text,role text,active boolean);
grant select on public.itech_members to authenticated;
grant usage on schema auth,itech_private to authenticated;
\ir ../db/category-management.sql
\ir ../db/category-mutations.sql
\ir ../db/category-inventory-integration.sql
insert into public.itech_members values('11111111-1111-4111-8111-111111111111','Test','member',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$
declare a jsonb;b jsonb;
begin
 a:=public.itech_category_mutate(null,null,'create','{"name":"Mechanical"}');
 b:=public.itech_category_mutate(null,null,'create',jsonb_build_object('name','Bearings','parent_id',a->>'id'));
 begin
 perform public.itech_category_mutate((a->>'id')::uuid,(a->>'updated_at')::timestamptz,'edit',jsonb_build_object('name','Mechanical','parent_id',b->>'id'));
 raise exception 'Cycle accepted' using errcode='XX000';
 exception when raise_exception then if sqlerrm<>'Jerarquía circular' then raise;end if;end;
 begin
 perform public.itech_category_mutate((a->>'id')::uuid,(a->>'updated_at')::timestamptz,'archive','{}');
 raise exception 'Parent archive accepted' using errcode='XX000';
 exception when raise_exception then if sqlerrm<>'Archiva primero las subcategorías activas' then raise;end if;end;
 if (select count(*) from public.itech_category_audit)<>2 then raise exception 'Audit mismatch';end if;
end $$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$begin
 if (select count(*) from public.itech_categories)<>0 then raise exception 'RLS leak';end if;
 begin perform public.itech_category_mutate(null,null,'create','{"name":"Forbidden"}');raise exception 'Unauthorized write accepted';exception when insufficient_privilege then null;end;
end$$;
rollback;
