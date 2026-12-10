-- Isolated QA candidate. No public endpoint or production migration.
begin;
create function itech_private.link_module_candidate(p_cycle uuid,p_serial text,p_installed_at timestamptz)
returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); w jsonb; r jsonb; m uuid; existing record; serial_text text:=btrim(coalesce(p_serial,''));
begin
 if actor is null or not exists(select 1 from public.itech_members where user_id=actor and active) or not exists(select 1 from itech_private.lifecycle_supervisor_candidate where user_id=actor) then raise exception 'Acceso no autorizado' using errcode='42501'; end if;
 if p_cycle is null or length(serial_text) not between 1 and 200 or p_installed_at is null or p_installed_at>now() then raise exception 'Datos inválidos'; end if;
 select dataset into strict w from public.itech_workspace where id='main' for update;
 select value into r from jsonb_array_elements(w->'replacement') where value->>'recordId'=p_cycle::text;
 if not found or nullif(btrim(r->>'stockPart'),'') is null or nullif(btrim(r->>'equipment'),'') is null or nullif(btrim(r->>'risAtEvent'),'') is null then raise exception 'Ciclo sin PR/RIS/SP verificados'; end if;
 if exists(select 1 from itech_private.replacement_cancellation_candidate where replacement_id=p_cycle) then raise exception 'Ciclo anulado'; end if;
 if (p_installed_at at time zone 'America/Puerto_Rico')::date is distinct from (r->>'installedOn')::date then raise exception 'Fecha no coincide'; end if;
 select i.module_id,a.serial,i.installed_at into existing from itech_private.module_installation_candidate i join itech_private.module_asset_candidate a using(module_id) where i.cycle_id=p_cycle;
 if found then
  if existing.serial=serial_text and existing.installed_at=p_installed_at then return existing.module_id; end if;
  raise exception 'Ciclo ya vinculado';
 end if;
 insert into itech_private.module_asset_candidate(part,serial) values(btrim(r->>'stockPart'),serial_text) on conflict(part,serial) do nothing;
 select module_id into strict m from itech_private.module_asset_candidate where part=btrim(r->>'stockPart') and serial=serial_text;
 insert into itech_private.module_installation_candidate(cycle_id,module_id,printer,ris_at_event,installed_at) values(p_cycle,m,r->>'equipment',r->>'risAtEvent',p_installed_at);
 return m;
end $$;
revoke all on function itech_private.link_module_candidate(uuid,text,timestamptz) from public,anon,authenticated;
commit;
