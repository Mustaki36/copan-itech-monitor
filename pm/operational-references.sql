create table public.pm_task_reference(plan_id uuid not null,task_id uuid not null,code text not null,revision text not null,page integer not null check(page>0),primary key(plan_id,task_id,code,revision,page),foreign key(plan_id,task_id) references public.pm_checklist(plan_id,id),foreign key(code,revision) references public.pm_documents);
alter table public.pm_task_reference enable row level security;
revoke all on public.pm_task_reference from anon,authenticated;
grant select,insert on public.pm_task_reference to authenticated;
create policy pm_ref_read on public.pm_task_reference for select to authenticated using(exists(select 1 from public.pm_members m join public.itech_members i using(user_id) where m.user_id=auth.uid() and m.active and i.active));
create policy pm_ref_insert on public.pm_task_reference for insert to authenticated with check(pm_internal.has_role('planner') and exists(select 1 from public.pm_plans p where p.id=plan_id and p.status='draft' and p.creator=auth.uid()) and exists(select 1 from public.pm_documents d where d.code=pm_task_reference.code and d.revision=pm_task_reference.revision and d.status='approved'));
create function pm_internal.require_correction() returns trigger language plpgsql set search_path='' as $$ begin if old.result='FAIL' and new.result='PASS' and (length(trim(new.evidence))=0 or new.evidence=old.evidence) then raise exception 'New corrective evidence required';end if;return new;end $$;
create trigger pm_require_correction before update on public.pm_results for each row execute function pm_internal.require_correction();
