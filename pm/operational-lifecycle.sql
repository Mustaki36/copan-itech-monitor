create function pm_internal.act(op text,p jsonb) returns void language plpgsql security definer set search_path='' as $$ declare u uuid:=auth.uid(); r text; o public.pm_orders; pid uuid; begin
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
end $$;
revoke all on function pm_internal.act(text,jsonb) from public,anon;
grant execute on function pm_internal.act(text,jsonb) to authenticated;
create function public.pm_action(op text,p jsonb) returns void language sql security invoker set search_path='' as $$ select pm_internal.act(op,p) $$;
revoke all on function public.pm_action(text,jsonb) from public,anon;
grant execute on function public.pm_action(text,jsonb) to authenticated;