-- Optional PM installation. This API reads the same protected tables as PM.
-- One stable statement captures the PM history and current workspace at one instant.
do $install$
begin
 if to_regclass('public.pm_orders') is null then return; end if;
 execute $ddl$
 create function public.itech_pm_execution_report()
 returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $report$
 declare snapshot jsonb;
 begin
  if not exists(select from public.pm_members m join public.itech_members i using(user_id)
    where m.user_id=auth.uid() and m.active and i.active) then
    raise exception 'Se requiere acceso activo a mantenimiento preventivo' using errcode='42501';
  end if;
  with events as (
    select h.order_id,h.id,h.at,'inspect'::text as action,h.actor,h.task_id,h.result,h.evidence,
           h.ris_at_event,h.printer_id_at_event
    from public.pm_result_history h
    union all
    select o.id,a.id,a.at,a.action,a.actor,null::uuid,null::text,null::text,
           a.ris_at_event,a.printer_id_at_event
    from public.pm_audit a join public.pm_orders o on o.id::text=a.detail->>'id'
    where a.action in ('start','review','close')
  ), page as (
    select e.*,p.ris as planned_ris,p.pr as pr,p.code as plan
    from events e join public.pm_orders o on o.id=e.order_id join public.pm_plans p on p.id=o.plan_id
    order by e.at,e.action,e.id limit 20001
  )
  select jsonb_build_object('revision',w.revision,'entries',(
    select coalesce(jsonb_agg(jsonb_build_object(
      'orderId',order_id,'machine',pr,'plan',plan,'plannedRis',planned_ris,'risAtEvent',ris_at_event,
      'printerId',printer_id_at_event,'occurred_at',at,'pmAction',action,'pmActor',actor,'pmTask',task_id,
      'pmResult',result,'pmEvidence',evidence) order by at,action,id),'[]'::jsonb)
    from page
  )) into strict snapshot from public.itech_workspace w where w.id='main';
  if jsonb_array_length(snapshot->'entries')>20000 then
    raise exception 'El historial PM supera 20,000 eventos. Solicita una exportación controlada.';
  end if;
  return snapshot;
 end $report$
 $ddl$;
 revoke all on function public.itech_pm_execution_report() from public, anon, authenticated;
 grant execute on function public.itech_pm_execution_report() to authenticated;
end $install$;
