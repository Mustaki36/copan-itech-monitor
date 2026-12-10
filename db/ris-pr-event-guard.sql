-- Apply immediately after ris-pr-catalog.sql in the same deployment transaction.
-- The two existing RPCs still own ledger, module, membership and retry validation.

alter table itech_private.module_replacement_request add column installed_at timestamptz;

create function itech_private.ris_at_verified_time(p_printer uuid,p_at timestamptz)
returns text language sql stable set search_path=pg_catalog as $$
 select r.code
 from itech_private.pr_assignments a join itech_private.ris_catalog r on r.ris_id=a.ris_id
 where a.printer_id=p_printer and coalesce(a.started_at,a.observed_at)<=p_at
   and (a.ended_at is null or p_at<a.ended_at)
$$;

create function itech_private.replacement_ris_at(p_operation uuid,p_printer uuid)
returns text language plpgsql stable set search_path=pg_catalog as $$
declare historical_ris text;
begin
 select itech_private.ris_at_verified_time(p_printer,q.installed_at) into historical_ris
 from itech_private.module_replacement_request q
 where q.operation_id=p_operation and q.actor=auth.uid();
 if not found then
   raise exception 'El reemplazo requiere la operación autenticada de módulos' using errcode='42501';
 end if;
 if historical_ris is null then
   raise exception 'No se puede verificar el RIS para la fecha y hora de instalación indicadas' using errcode='23514';
 end if;
 return historical_ris;
end $$;

-- Upgrade the two statements at their existing transaction boundaries. Verify the
-- anchors first so a changed backend cannot silently receive a partial patch.
do $migration$
declare definition text;
 module_anchor text:='insert into itech_private.module_replacement_request(operation_id,actor) values(p_operation,actor);';
 inventory_anchor text:=$anchor$'risAtEvent',printer->>'ris'$anchor$;
begin
 select pg_get_functiondef('itech_private.module_replace(uuid,jsonb,text,timestamptz,uuid)'::regprocedure) into definition;
 if array_length(string_to_array(definition,module_anchor),1)<>2 then
   raise exception 'Revisar contrato vigente de module_replace antes de migrar';
 end if;
 execute replace(definition,module_anchor,
   'insert into itech_private.module_replacement_request(operation_id,actor,installed_at) values(p_operation,actor,p_installed_at);');
 select pg_get_functiondef('itech_private.inventory_apply_v053(uuid,jsonb)'::regprocedure) into definition;
 if array_length(string_to_array(definition,inventory_anchor),1)<>2 then
   raise exception 'Revisar contrato vigente de inventory_apply_v053 antes de migrar';
 end if;
 execute replace(definition,inventory_anchor,
   $replacement$'risAtEvent',itech_private.replacement_ris_at(p_operation_id,(printer->>'recordId')::uuid)$replacement$);
end $migration$;

create function itech_private.guard_event_snapshot()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare kind text;
begin
 if new.id<>'main' then return new; end if;
 foreach kind in array array['inspection','replacement'] loop
  if old.dataset->kind is not distinct from new.dataset->kind then continue; end if;
  if exists (
    select from jsonb_array_elements(new.dataset->kind) n
    join jsonb_array_elements(old.dataset->kind) o on n->>'recordId'=o->>'recordId'
    where n->'equipment' is distinct from o->'equipment' or n->'risAtEvent' is distinct from o->'risAtEvent'
       or n->'date' is distinct from o->'date' or n->'installedOn' is distinct from o->'installedOn'
  ) then raise exception 'La identidad, el RIS y la fecha de la intervención son históricos' using errcode='23514'; end if;
 end loop;
 if new.dataset->'inspection' is distinct from old.dataset->'inspection' and exists (
   select from jsonb_array_elements(new.dataset->'inspection') n
   left join jsonb_array_elements(new.dataset->'printer') p on p->>'machine'=n->>'equipment'
   where not exists(select from jsonb_array_elements(old.dataset->'inspection') o where o->>'recordId'=n->>'recordId')
     and (nullif(n->>'risAtEvent','') is null or nullif(n->>'date','') is null
          or (n->>'date')::timestamptz>clock_timestamp()
          or n->>'risAtEvent' is distinct from itech_private.ris_at_verified_time((p->>'recordId')::uuid,(n->>'date')::timestamptz))
 ) then raise exception 'El RIS de la inspección requiere una asignación verificada a la fecha de la lectura' using errcode='23514'; end if;
 return new;
end $$;

-- The workspace's persistence trigger assigns recordId before historical comparisons.
create trigger zzz_itech_event_snapshot before update of dataset on public.itech_workspace
for each row execute function itech_private.guard_event_snapshot();
revoke all on function itech_private.ris_at_verified_time(uuid,timestamptz),
 itech_private.replacement_ris_at(uuid,uuid),itech_private.guard_event_snapshot() from public,anon,authenticated;
