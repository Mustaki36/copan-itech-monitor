\set ON_ERROR_STOP on
-- Prerequisite to the release rehearsal, exclusively on the synthetic module database.
-- The five PM relations use the operational columns and the RPC/trigger bodies of v0.02.2.
-- Supporting member, SOP, acknowledgement and checklist relations expose only fields those bodies use.
begin;
do $$ begin
  if current_database()<>'module_release_qa' or not exists(select from public.itech_members where display_name='QA supervisor') then
    raise exception 'Requires the isolated module_release_qa fixture'; end if;
end $$;
create schema pm_internal;
create schema storage;
create table storage.objects(bucket_id text,name text,primary key(bucket_id,name));
create table public.pm_members(user_id uuid primary key,role text,active boolean);
create table public.pm_plans(id uuid primary key default gen_random_uuid(),ris text,pr text,code text,revision int,
  status text default 'draft',creator uuid default auth.uid(),approver uuid);
create table public.pm_orders(id uuid primary key default gen_random_uuid(),plan_id uuid references public.pm_plans,
  original_due date,technician uuid,status text default 'planned',closed_at timestamptz);
create table public.pm_results(order_id uuid references public.pm_orders,task_id uuid,result text,
  evidence text,actor uuid default auth.uid(),at timestamptz default now(),primary key(order_id,task_id));
create table public.pm_result_history(id bigint generated always as identity primary key,order_id uuid,task_id uuid,
  result text,evidence text,actor uuid,at timestamptz default now());
create table public.pm_audit(id bigint generated always as identity primary key,actor uuid,at timestamptz default now(),action text,detail jsonb);
create table public.pm_checklist(id uuid primary key,plan_id uuid);
create table public.pm_plan_sop(plan_id uuid, code text,revision text);
create table public.pm_documents(code text,revision text,status text,object_path text);
create table public.pm_sop_ack(order_id uuid,actor uuid,code text,revision text);
CREATE OR REPLACE FUNCTION pm_internal.act(op text, p jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ declare u uuid:=auth.uid(); r text; o public.pm_orders; pid uuid; begin
select m.role into r from public.pm_members m join public.itech_members i using(user_id) where m.user_id=u and m.active and i.active;
if r is null then raise exception 'Unauthorized' using errcode='42501'; end if;
if op='approve_plan' and r='supervisor' then
pid:=(p->>'id')::uuid;
update public.pm_plans set status='approved',approver=u where id=pid and status='draft' and creator<>u and exists(select 1 from public.pm_checklist c where c.plan_id=pid) and exists(select 1 from public.pm_plan_sop s join public.pm_documents d using(code,revision) join storage.objects b on b.bucket_id='pm-private' and b.name=d.object_path where s.plan_id=pid and d.status='approved');
if not found then raise exception 'Plan not eligible'; end if;
elsif op='assign' and r='supervisor' then
insert into public.pm_orders(plan_id,original_due,technician) select id,(p->>'due')::date,(p->>'technician')::uuid from public.pm_plans where id=(p->>'id')::uuid and status='approved' and exists(select 1 from public.pm_members m join public.itech_members i using(user_id) where m.user_id=(p->>'technician')::uuid and m.role='technician' and m.active and i.active);
if not found then raise exception 'Assignment not eligible';end if;
elsif op in ('start','inspect','review','close') then
select * into o from public.pm_orders where id=(p->>'id')::uuid for update;
if not found then raise exception 'Order unavailable';end if;
if op='start' and r='technician' and o.technician=u and o.status='planned' and exists(select 1 from public.pm_plan_sop s join public.pm_documents d using(code,revision) join storage.objects b on b.bucket_id='pm-private' and b.name=d.object_path where s.plan_id=o.plan_id and d.status='approved') then update public.pm_orders set status='in_progress' where id=o.id;
elsif op='inspect' and r='technician' and o.technician=u and o.status='in_progress' and exists(select 1 from public.pm_checklist where plan_id=o.plan_id and id=(p->>'task')::uuid) then insert into public.pm_results(order_id,task_id,result,evidence,actor) values(o.id,(p->>'task')::uuid,p->>'result',p->>'evidence',u) on conflict(order_id,task_id) do update set result=excluded.result,evidence=excluded.evidence,actor=u,at=now();
elsif op='review' and r='technician' and o.technician=u and o.status='in_progress' and exists(select 1 from public.pm_checklist where plan_id=o.plan_id) and not exists(select 1 from public.pm_checklist c where c.plan_id=o.plan_id and not exists(select 1 from public.pm_results x where x.order_id=o.id and x.task_id=c.id and x.result='PASS')) then update public.pm_orders set status='review' where id=o.id;
elsif op='close' and r='supervisor' and o.technician<>u and o.status='review' then update public.pm_orders set status='closed',closed_at=now() where id=o.id;
else raise exception 'Unauthorized transition' using errcode='42501';end if;
else raise exception 'Unauthorized operation' using errcode='42501';end if;
insert into public.pm_audit(actor,action,detail) values(u,op,p);
end $function$;
CREATE OR REPLACE FUNCTION pm_internal.capture_result()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ begin insert into public.pm_result_history(order_id,task_id,result,evidence,actor,at) values(new.order_id,new.task_id,new.result,new.evidence,new.actor,new.at);return new;end $function$;
CREATE OR REPLACE FUNCTION public.pm_action(op text, p jsonb)
 RETURNS void
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select pm_internal.act(op,p) $function$;
CREATE OR REPLACE FUNCTION pm_internal.require_ack()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$ begin if old.status='planned' and new.status='in_progress' and not exists(select 1 from public.pm_sop_ack a join public.pm_plan_sop s on s.plan_id=new.plan_id and s.code=a.code and s.revision=a.revision where a.order_id=new.id and a.actor=new.technician) then raise exception 'SOP acknowledgement required';end if;return new;end $function$;
CREATE OR REPLACE FUNCTION pm_internal.require_correction()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$ begin if old.result='FAIL' and new.result='PASS' and (length(trim(new.evidence))=0 or new.evidence=old.evidence) then raise exception 'New corrective evidence required';end if;return new;end $function$;
CREATE TRIGGER pm_require_ack BEFORE UPDATE ON public.pm_orders FOR EACH ROW EXECUTE FUNCTION pm_internal.require_ack();
CREATE TRIGGER pm_capture_result AFTER INSERT OR UPDATE ON public.pm_results FOR EACH ROW EXECUTE FUNCTION pm_internal.capture_result();
CREATE TRIGGER pm_require_correction BEFORE UPDATE ON public.pm_results FOR EACH ROW EXECUTE FUNCTION pm_internal.require_correction();
revoke all on function pm_internal.act(text,jsonb),public.pm_action(text,jsonb) from public,anon,authenticated;
grant usage on schema pm_internal to authenticated;
grant execute on function pm_internal.act(text,jsonb),public.pm_action(text,jsonb) to authenticated;
alter table public.pm_members enable row level security;
grant select on public.pm_members to authenticated;
create policy own_pm_membership on public.pm_members for select to authenticated using (user_id=auth.uid());
grant select on public.pm_orders,public.pm_results,public.pm_result_history,public.pm_audit,public.pm_plans to authenticated;
insert into public.pm_members values('11111111-1111-4111-8111-111111111111','supervisor',true),
  ('22222222-2222-4222-8222-222222222222','technician',true);
-- Pre-existing facts have no independent timestamp/location evidence.
insert into public.pm_plans(id,ris,pr,code,revision,status) values
  ('aa000000-0000-4000-8000-000000000001','800','PR-87000','QA-HIST',1,'approved');
insert into public.pm_orders(id,plan_id,status) values
  ('aa000000-0000-4000-8000-000000000002','aa000000-0000-4000-8000-000000000001','closed');
insert into public.pm_results(order_id,task_id,result,evidence) values
  ('aa000000-0000-4000-8000-000000000002','aa000000-0000-4000-8000-000000000003','PASS','qa-legacy');
insert into public.pm_audit(action,detail) values('inspect','{"id":"aa000000-0000-4000-8000-000000000002"}');
commit;
