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
reset role;
create table public.itech_workspace(id text primary key,dataset jsonb,revision bigint,updated_at timestamptz,updated_by uuid);
create table itech_private.inventory_operations_v053(operation_id uuid primary key,actor uuid,action text,request jsonb,result jsonb,target_revision bigint,dataset_hash text,transaction_id text,reverse_of uuid);
create table itech_private.inventory_movements_v053(operation_id uuid,line_no int,stock_id uuid,kind text,part text,location text,locker text,drawer text,before_qty bigint,delta bigint,after_qty bigint,actor uuid,actor_name text,reason text,reference text,revision bigint,occurred_at timestamptz,related_stock_id uuid);
create function itech_private.qty_v053(text) returns bigint language sql immutable as $q$select $1::bigint$q$;
create function itech_private.key_v053(jsonb) returns text language sql immutable as $q$select concat_ws('|',$1->>'part',$1->>'location',$1->>'locker',$1->>'locationDetail')$q$;
insert into public.itech_workspace values('main','{"inventory":[],"replacement":[],"printer":[],"inspection":[]}',0,now(),null);
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $test$
declare cat uuid; saved jsonb; ver timestamptz; stock uuid; op uuid:=gen_random_uuid(); req jsonb; r jsonb; item jsonb;
begin
 select id into cat from public.itech_categories where name='Bearings';
 req:=jsonb_build_object('action','new','part','TEST-001','location','Test shelf','quantity',5,'reason','Test opening','categoryId',cat);
 r:=itech_private.inventory_apply_v053(op,req);
 stock:=(r->'balances'->0->>'stockId')::uuid;
 r:=itech_private.inventory_apply_v053(op,req);
 if not (r->>'duplicate')::boolean then raise exception 'Idempotency failed';end if;
 perform itech_private.inventory_apply_v053(gen_random_uuid(),jsonb_build_object('action','withdraw','recordId',stock,'quantity',2,'reason','Test withdrawal'));
 select dataset->'inventory'->0 into item from public.itech_workspace where id='main';
 if item->>'categoryId' is distinct from cat::text or item->>'quantity' is distinct from '3' or jsonb_array_length(item->'history')<>2 then raise exception 'Stock integrity failed: %',item;end if;
 if (select count(*) from itech_private.inventory_movements_v053)<>2 then raise exception 'Movement audit mismatch';end if;
 saved:=item;
 select updated_at into ver from public.itech_categories where id=cat;
 perform public.itech_category_mutate(cat,ver,'edit',jsonb_build_object('name','Renamed Bearings','parent_id',(select parent_id from public.itech_categories where id=cat)));
 begin
 perform public.itech_category_mutate(cat,ver,'archive','{}');
 raise exception 'Stale version accepted' using errcode='XX000';
 exception when serialization_failure then null;end;
 select updated_at into ver from public.itech_categories where id=cat;
 perform public.itech_category_mutate(cat,ver,'archive','{}');
 select dataset->'inventory'->0 into item from public.itech_workspace where id='main';
 if item is distinct from saved then raise exception 'Category mutation changed stock or history';end if;
 begin
 perform itech_private.inventory_apply_v053(gen_random_uuid(),req||jsonb_build_object('part','TEST-002'));
 raise exception 'Archived category accepted' using errcode='XX000';
 exception when raise_exception then if sqlerrm<>'Categoría activa no encontrada' then raise;end if;end;
 if (select count(*) from itech_private.inventory_movements_v053)<>2 then raise exception 'Rejected movement changed audit';end if;
end$test$;
rollback;
