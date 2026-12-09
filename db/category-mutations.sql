-- Apply after category-management.sql in an isolated test database.
create table public.itech_category_audit (
 id uuid primary key default gen_random_uuid(),
 category_id uuid not null references public.itech_categories(id) on delete restrict,
 actor uuid not null,
 action text not null check(action in ('create','edit','archive','reactivate')),
 before_data jsonb, after_data jsonb not null,
 occurred_at timestamptz not null default now()
);
alter table public.itech_category_audit enable row level security;
revoke all on public.itech_category_audit from anon, authenticated;
grant select on public.itech_category_audit to authenticated;
create policy category_audit_member_read on public.itech_category_audit for select to authenticated using (exists(select 1 from public.itech_members m where m.user_id=(select auth.uid()) and m.active));

create function itech_private.category_mutate(p_id uuid,p_expected timestamptz,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor_id uuid:=auth.uid(); old_row public.itech_categories%rowtype; new_row public.itech_categories%rowtype; parent uuid; nm text;
begin
 if actor_id is null or not exists(select 1 from public.itech_members where user_id=actor_id and active) then raise exception 'Acceso no autorizado' using errcode='42501'; end if;
 if p_action is null or p_action not in ('create','edit','archive','reactivate') then raise exception 'Acción inválida'; end if;
 if p_data is null or jsonb_typeof(p_data)<>'object' or octet_length(p_data::text)>4000 then raise exception 'Datos inválidos'; end if;
 perform pg_advisory_xact_lock(6092026);
 if p_action<>'create' then
  select * into strict old_row from public.itech_categories where id=p_id for update;
  if p_expected is distinct from old_row.updated_at then raise exception 'La categoría cambió; recarga antes de editar' using errcode='40001'; end if;
 end if;
 if p_action in ('create','edit') then
  nm:=btrim(coalesce(p_data->>'name','')); parent:=nullif(p_data->>'parent_id','')::uuid;
  if parent is not null then
   if not exists(select 1 from public.itech_categories where id=parent and not archived) then raise exception 'Categoría superior no disponible'; end if;
   if exists(with recursive ancestors(id,parent_id) as (select id,parent_id from public.itech_categories where id=parent union select c.id,c.parent_id from public.itech_categories c join ancestors a on c.id=a.parent_id) select 1 from ancestors where id=p_id) then raise exception 'Jerarquía circular'; end if;
  end if;
  if p_action='create' then
   if p_id is not null then raise exception 'ID de creación debe ser nulo'; end if;
   insert into public.itech_categories(name,parent_id,description,icon,color) values(nm,parent,coalesce(p_data->>'description',''),coalesce(p_data->>'icon','folder'),coalesce(p_data->>'color','#547da6')) returning * into new_row;
  else
   update public.itech_categories set name=nm,parent_id=parent,description=coalesce(p_data->>'description',''),icon=coalesce(p_data->>'icon','folder'),color=coalesce(p_data->>'color','#547da6'),updated_at=clock_timestamp() where id=p_id returning * into new_row;
  end if;
 elsif p_action='archive' then
  if exists(select 1 from public.itech_categories where parent_id=p_id and not archived) then raise exception 'Archiva primero las subcategorías activas'; end if;
  update public.itech_categories set archived=true,updated_at=clock_timestamp() where id=p_id returning * into new_row;
 else
  if old_row.parent_id is not null and not exists(select 1 from public.itech_categories where id=old_row.parent_id and not archived) then raise exception 'Reactiva primero la categoría superior'; end if;
  update public.itech_categories set archived=false,updated_at=clock_timestamp() where id=p_id returning * into new_row;
 end if;
 insert into public.itech_category_audit(category_id,actor,action,before_data,after_data) values(new_row.id,actor_id,p_action,case when p_action='create' then null else to_jsonb(old_row) end,to_jsonb(new_row));
 return to_jsonb(new_row);
end $$;
revoke all on function itech_private.category_mutate(uuid,timestamptz,text,jsonb) from public,anon,authenticated;
grant execute on function itech_private.category_mutate(uuid,timestamptz,text,jsonb) to authenticated;
create function public.itech_category_mutate(p_id uuid,p_expected timestamptz,p_action text,p_data jsonb)
returns jsonb language sql security invoker set search_path=pg_catalog as $$ select itech_private.category_mutate(p_id,p_expected,p_action,p_data) $$;
revoke all on function public.itech_category_mutate(uuid,timestamptz,text,jsonb) from public,anon;
grant execute on function public.itech_category_mutate(uuid,timestamptz,text,jsonb) to authenticated;
-- Stock UUID association requires integration with inventory_apply_v053 and its guard.
