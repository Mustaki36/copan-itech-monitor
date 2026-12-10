\set ON_ERROR_STOP on
-- Runs only inside the disposable v023 PostgreSQL fixture from module-rpc-db.sql.
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',false);
create function pg_temp.catalog(request jsonb) returns jsonb language sql as $$
 select public.itech_catalog_apply(gen_random_uuid(),revision,request) from public.itech_workspace where id='main'
$$;
select pg_temp.catalog('{"action":"pr_create","code":"PR-872300","model":"QA"}')->>'id' as history_pr \gset
select pg_temp.catalog('{"action":"ris_create","code":"872128"}')->>'id' as history_origin \gset
select pg_temp.catalog('{"action":"ris_create","code":"872129"}')->>'id' as history_destination \gset
select pg_temp.catalog(jsonb_build_object('action','assign','id',:'history_pr','risId',:'history_origin'));
select clock_timestamp() as placed \gset
select pg_temp.catalog(jsonb_build_object('action','assign','id',:'history_pr','risId',:'history_destination'));
select set_config('qa.history.placed',:'placed',false);
do $test$
declare pr constant text:='PR-872300'; placed timestamptz:=current_setting('qa.history.placed')::timestamptz;
 operation uuid:=gen_random_uuid(); stock text; request jsonb; result jsonb; before_ws jsonb; event jsonb; cycle jsonb;
begin
 select s->>'recordId' into strict stock from public.itech_workspace w,lateral jsonb_array_elements(w.dataset->'inventory') s
 where w.id='main' and s->>'part'='QA-MODULE' and (s->>'quantity')::int>0 limit 1;
 request:=jsonb_build_object('action','replacement','reason','QA historia aislada','recordId',stock,
   'replacement',jsonb_build_object('equipment',pr,'old','QA retirado','new','QA instalado','tech','QA',
     'installedOn',(placed at time zone 'America/Puerto_Rico')::date));
 select dataset into before_ws from public.itech_workspace where id='main';
 begin
   perform public.itech_module_replace(gen_random_uuid(),jsonb_set(request,'{replacement,installedOn}','"2001-01-01"'),
     'QA-UNKNOWN-DATE','2001-01-01 12:00-04',null);
   raise exception 'Se inventó el RIS anterior al primer intervalo' using errcode='XX000';
 exception when check_violation then null; end;
 if (select dataset from public.itech_workspace where id='main')<>before_ws then raise exception 'No se revirtió el inventario'; end if;

 result:=public.itech_module_replace(operation,request,'QA-HISTORICAL-UNIT',placed,null);
 select x into strict event from public.itech_workspace w,lateral jsonb_array_elements(w.dataset->'replacement') x
 where w.id='main' and x->>'recordId'=result->>'replacementId';
 select x into strict cycle from jsonb_array_elements(public.itech_module_state()->'cycles') x where x->>'cycleId'=event->>'recordId';
 if event->>'risAtEvent' is distinct from '872128' or cycle->>'risAtEvent' is distinct from '872128' then
   raise exception 'El reemplazo o el módulo registra el RIS de hoy en vez del RIS de intervención';
 end if;
 if (public.itech_module_replace(operation,request,'QA-HISTORICAL-UNIT',placed,null)->>'duplicate') is distinct from 'true' then
   raise exception 'Un reintento idéntico creó otra intervención';
 end if;
 -- An optional legacy snapshot must stay absent; ordinary note edits remain available.
 begin
   update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection,0,risAtEvent}','"inventado"'),revision=revision+1
    where id='main';
   raise exception 'Cambió el RIS de una inspección existente' using errcode='XX000';
 exception when check_violation then null; end;
end $test$;
reset role;
\echo PASS backdated replacement and physical cycle use the verified event RIS, continue to share one identity, reject an unknown interval atomically and preserve old inspection snapshots
