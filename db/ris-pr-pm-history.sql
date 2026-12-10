-- The PM plan keeps its planned RIS. New work records the physical assignment
-- visible when the authorized PM operation executes. An unknown RIS stays NULL.
create table itech_backup_0023.pm_manifest(relation text primary key, row_digest text not null);
revoke all on itech_backup_0023.pm_manifest from public,anon,authenticated;
alter table itech_backup_0023.pm_manifest enable row level security;

create function itech_private.pm_physical_assignment(p_plan uuid)
returns table(printer_id uuid,ris text)
language plpgsql security definer set search_path=pg_catalog as $$
begin
  -- Transfers and PM events serialize at the same workspace row. The lock lasts
  -- through the result-history and audit inserts of this PM transaction.
  perform 1 from public.itech_workspace where id='main' for share;
  return query select i.printer_id,r.code
  from public.pm_plans p
  join itech_private.pr_identity i on upper(btrim(i.code))=upper(btrim(p.pr))
  left join itech_private.pr_assignments a on a.printer_id=i.printer_id and a.ended_at is null
  left join itech_private.ris_catalog r on r.ris_id=a.ris_id
  where p.id=p_plan;
end $$;

create function itech_private.capture_pm_order_assignment()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if tg_op='INSERT' then
    new.ris_at_start:=null; new.printer_id_at_start:=null;
    new.ris_at_close:=null; new.printer_id_at_close:=null;
  else
    new.ris_at_start:=old.ris_at_start; new.printer_id_at_start:=old.printer_id_at_start;
    new.ris_at_close:=old.ris_at_close; new.printer_id_at_close:=old.printer_id_at_close;
  end if;
  if new.status='in_progress' and (tg_op='INSERT' or old.status is distinct from new.status) then
    select a.printer_id,a.ris into new.printer_id_at_start,new.ris_at_start
      from itech_private.pm_physical_assignment(new.plan_id) a;
  elsif new.status='closed' and (tg_op='INSERT' or old.status is distinct from new.status) then
    select a.printer_id,a.ris into new.printer_id_at_close,new.ris_at_close
      from itech_private.pm_physical_assignment(new.plan_id) a;
  end if;
  return new;
end $$;

create function itech_private.capture_pm_event_assignment()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare target_plan uuid;
begin
  if tg_table_name='pm_audit' then
    if new.action in ('start','inspect','review','close') then
      select plan_id into target_plan from public.pm_orders where id=(new.detail->>'id')::uuid;
    elsif new.action in ('assign','approve_plan') then
      target_plan:=(new.detail->>'id')::uuid;
    end if;
  else
    select plan_id into target_plan from public.pm_orders where id=new.order_id;
  end if;
  new.ris_at_event:=null; new.printer_id_at_event:=null;
  if target_plan is not null then
    select a.printer_id,a.ris into new.printer_id_at_event,new.ris_at_event
      from itech_private.pm_physical_assignment(target_plan) a;
  end if;
  return new;
end $$;
revoke all on function itech_private.pm_physical_assignment(uuid),itech_private.capture_pm_order_assignment(),
  itech_private.capture_pm_event_assignment() from public,anon,authenticated;

do $install$
declare rel text; digest text;
begin
  -- Older disposable deployments can lack the optional PM subsystem entirely.
  if not exists(select from pg_class where relnamespace='public'::regnamespace
      and relname in ('pm_plans','pm_orders','pm_results','pm_result_history','pm_audit')) then return; end if;
  if to_regclass('public.pm_plans') is null then raise exception 'Missing PM plan table'; end if;
  foreach rel in array array['pm_orders','pm_results','pm_result_history','pm_audit'] loop
    execute format('lock table public.%I in share row exclusive mode',rel);
    execute format('select md5(coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t))::text,''[]'')) from public.%I t',rel) into digest;
    insert into itech_backup_0023.pm_manifest values(rel,digest);
    if rel='pm_orders' then
      alter table public.pm_orders add column ris_at_start text, add column printer_id_at_start uuid,
        add column ris_at_close text, add column printer_id_at_close uuid;
      create trigger itech_pm_order_assignment before insert or update on public.pm_orders
        for each row execute function itech_private.capture_pm_order_assignment();
    else
      execute format('alter table public.%I add column ris_at_event text, add column printer_id_at_event uuid',rel);
      execute format('create trigger itech_pm_event_assignment before %s on public.%I for each row execute function itech_private.capture_pm_event_assignment()',
        case when rel='pm_results' then 'insert or update' else 'insert' end,rel);
    end if;
  end loop;
end $install$;
