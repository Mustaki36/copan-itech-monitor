-- Apply after the v053 inventory ledger and the three db/module-*-candidate.sql
-- files (lifecycle, cancellation, identity). All objects and grants commit together.
begin;

alter table itech_private.module_installation_candidate
  add column linked_by uuid,
  add column ended_by uuid,
  add column previous_cycle_id uuid references itech_private.module_installation_candidate(cycle_id),
  add column source_operation_id uuid unique references itech_private.inventory_operations_v053(operation_id);

create unique index module_one_active_per_pr on itech_private.module_installation_candidate(printer) where ended_at is null;

create function itech_private.require_module_member(p_manage boolean)
returns uuid language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor uuid := auth.uid();
begin
  if actor is null or not exists (
    select 1 from public.itech_members where user_id=actor and active
  ) or (p_manage and not exists (
    select 1 from itech_private.lifecycle_supervisor_candidate where user_id=actor
  )) then
    raise exception 'Acceso no autorizado' using errcode='42501';
  end if;
  return actor;
end $$;

create function itech_private.module_state()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare state_actor uuid := itech_private.require_module_member(false); result jsonb;
begin
  select jsonb_build_object(
    'revision',max(w.revision),'canManage',exists(select 1 from itech_private.lifecycle_supervisor_candidate where user_id=state_actor),
    'cycles',coalesce(jsonb_agg(jsonb_build_object(
      'cycleId',r->>'recordId','part',r->>'stockPart','printer',r->>'equipment','risAtEvent',r->>'risAtEvent',
      'moduleId',i.module_id,'serial',a.serial,'installedAt',i.installed_at,'endedAt',i.ended_at,
      'linkedBy',i.linked_by,'endedBy',i.ended_by,'previousCycleId',i.previous_cycle_id,
      'status',case when c.replacement_id is not null then 'voided' when i.ended_at is not null then 'ended'
                    when i.module_id is not null then 'installed' else 'unverified' end,
      'cancellation',case when c.replacement_id is not null then jsonb_build_object(
        'kind',c.kind,'reason',c.reason,'reference',c.reference,'at',c.created_at,'actor',c.actor,'operationId',c.operation_id
      ) end
    ) order by line.ordinality) filter(where r is not null),'[]'::jsonb)
  ) into result
  from public.itech_workspace w
  left join lateral jsonb_array_elements(w.dataset->'replacement') with ordinality line(r,ordinality) on true
  left join itech_private.module_installation_candidate i on i.cycle_id::text=r->>'recordId'
  left join itech_private.module_asset_candidate a using(module_id)
  left join itech_private.replacement_cancellation_candidate c on c.replacement_id::text=r->>'recordId'
  where w.id='main';
  return result;
end $$;

-- A linked legacy replacement also becomes immutable. Existing inspections without
-- an identified unit stay readable. New identified readings bind to the installed unit.
create function itech_private.guard_module_records()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare reading jsonb; previous jsonb;
begin
  if new.dataset->'replacement' is distinct from old.dataset->'replacement' and exists (
    select 1 from jsonb_array_elements(old.dataset->'replacement') r
    where (exists(select 1 from itech_private.module_installation_candidate i where i.cycle_id::text=r->>'recordId')
      or exists(select 1 from itech_private.replacement_cancellation_candidate c where c.replacement_id::text=r->>'recordId'))
      and not exists(select 1 from jsonb_array_elements(new.dataset->'replacement') n where n=r)
  ) then
    raise exception 'El reemplazo trazado conserva su registro original' using errcode='23514';
  end if;
  if new.dataset->'inspection' is distinct from old.dataset->'inspection' then
    if exists(select 1 from jsonb_array_elements(new.dataset->'inspection') n
      where nullif(n->>'moduleCycleId','') is null and nullif(n->>'moduleId','') is null
        and not exists(select 1 from jsonb_array_elements(old.dataset->'inspection') o
          where o->>'recordId'=n->>'recordId' and o->>'equipment' is not distinct from n->>'equipment')
        and exists(select 1 from itech_private.module_installation_candidate i
          where i.printer=n->>'equipment' and i.ended_at is null)
    ) then raise exception 'Selecciona la unidad instalada para registrar la lectura' using errcode='23514'; end if;
    for previous in select value from jsonb_array_elements(old.dataset->'inspection')
       where nullif(value->>'moduleCycleId','') is not null or nullif(value->>'moduleId','') is not null loop
      if not exists(select 1 from jsonb_array_elements(new.dataset->'inspection') n where n=previous) then
        raise exception 'La lectura trazada conserva su registro original' using errcode='23514';
      end if;
    end loop;
    for reading in select n from jsonb_array_elements(new.dataset->'inspection') n
      where (nullif(n->>'moduleCycleId','') is not null or nullif(n->>'moduleId','') is not null)
        and not exists(select 1 from jsonb_array_elements(old.dataset->'inspection') o
          where o->>'recordId'=n->>'recordId' and o->>'moduleId'=n->>'moduleId'
            and o->>'moduleCycleId'=n->>'moduleCycleId') loop
      if coalesce(reading->>'remaining','') !~ '^[0-9]{1,3}([.][0-9]{1,10})?$'
        then raise exception 'Vida restante inválida' using errcode='23514'; end if;
      if (reading->>'remaining')::numeric>100 then raise exception 'La vida restante supera el cien por ciento' using errcode='23514'; end if;
      if not exists(select 1 from jsonb_array_elements(new.dataset->'printer') p
        where p->>'machine'=reading->>'equipment' and p->>'ris'=reading->>'risAtEvent' and btrim(p->>'ris')<>'')
      then raise exception 'El RIS no corresponde a la asignación actual del PR' using errcode='23514'; end if;
      if not exists(select 1 from itech_private.module_installation_candidate i
        join itech_private.module_asset_candidate a using(module_id)
        where a.serial=reading->>'moduleSerial' and i.cycle_id::text=reading->>'moduleCycleId' and i.module_id::text=reading->>'moduleId'
          and i.printer=reading->>'equipment' and i.ended_at is null
          and (reading->>'date')::timestamptz between i.installed_at and clock_timestamp()
          and not exists(select 1 from itech_private.replacement_cancellation_candidate c where c.replacement_id=i.cycle_id)
      ) then raise exception 'La lectura requiere un módulo instalado en este PR y una fecha válida' using errcode='23514'; end if;
    end loop;
  end if;
  return new;
end $$;
create trigger zz_itech_module_records before update of dataset on public.itech_workspace
for each row execute function itech_private.guard_module_records();

-- Shared workspace lock orders inventory, installation changes and inspection writes.
-- Touching only revision on a lifecycle-only mutation wakes existing realtime clients.
create function itech_private.module_touch(p_actor uuid)
returns void language sql set search_path=pg_catalog as $$
  update public.itech_workspace set revision=revision+1, updated_by=p_actor, updated_at=clock_timestamp() where id='main'
$$;

create function itech_private.module_link(p_cycle uuid,p_serial text,p_installed_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid := itech_private.require_module_member(true); asset uuid; existed boolean; w jsonb; r jsonb;
begin
  select dataset into strict w from public.itech_workspace where id='main' for update;
  select value into strict r from jsonb_array_elements(w->'replacement') where value->>'recordId'=p_cycle::text;
  select exists(select 1 from itech_private.module_installation_candidate where cycle_id=p_cycle) into existed;
  if not existed and nullif(r->>'inventoryOperationId','') is null and (
    not exists(select 1 from jsonb_array_elements(w->'printer') p where p->>'machine'=r->>'equipment')
    or not exists(select 1 from jsonb_array_elements(w->'inventory') s where s->>'part'=r->>'stockPart')
  ) then raise exception 'No se pudo verificar el PR o SP del reemplazo histórico'; end if;
  if nullif(r->>'inventoryOperationId','') is not null and not exists (
    select 1 from itech_private.inventory_operations_v053 o where o.operation_id::text=r->>'inventoryOperationId'
    and o.action='replacement' and o.result->>'replacementId'=p_cycle::text
  ) then raise exception 'No se pudo verificar el retiro de inventario del ciclo'; end if;
  if exists(select 1 from itech_private.inventory_operations_v053 original
    join itech_private.inventory_operations_v053 reversal on reversal.reverse_of=original.operation_id
    where original.action='replacement' and original.result->>'replacementId'=p_cycle::text) then
    raise exception 'El retiro de inventario de este ciclo ya fue revertido';
  end if;
  asset:=itech_private.link_module_candidate(p_cycle,p_serial,p_installed_at);
  if not existed then
    if exists(select 1 from itech_private.module_installation_candidate where (module_id=asset or printer=r->>'equipment')
      and cycle_id<>p_cycle and (ended_at is null or ended_at>p_installed_at)) then
      raise exception 'La unidad o el PR ya tiene una instalación en este intervalo' using errcode='23514';
    end if;
    update itech_private.module_installation_candidate set linked_by=actor where cycle_id=p_cycle;
    perform itech_private.module_touch(actor);
  end if;
  return jsonb_build_object('cycleId',p_cycle,'moduleId',asset,'duplicate',existed);
end $$;

create function itech_private.end_module_cycle(p_cycle uuid,p_ended_at timestamptz,p_actor uuid)
returns uuid language plpgsql set search_path=pg_catalog as $$
declare installation itech_private.module_installation_candidate%rowtype;
begin
  select * into strict installation from itech_private.module_installation_candidate where cycle_id=p_cycle for update;
  if installation.ended_at is not null then raise exception 'El ciclo ya está cerrado'; end if;
  if p_ended_at is null or not isfinite(p_ended_at) or p_ended_at<installation.installed_at or p_ended_at>clock_timestamp() then
    raise exception 'Fecha de retiro inválida';
  end if;
  if exists(select 1 from public.itech_workspace w, lateral jsonb_array_elements(w.dataset->'inspection') r
    where w.id='main' and r->>'moduleCycleId'=p_cycle::text and (r->>'date')::timestamptz>p_ended_at) then
    raise exception 'El retiro precede una inspección registrada para esta unidad';
  end if;
  update itech_private.module_installation_candidate set ended_at=p_ended_at,ended_by=p_actor where cycle_id=p_cycle;
  return installation.module_id;
end $$;

create function itech_private.module_end(p_cycle uuid,p_ended_at timestamptz)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid := itech_private.require_module_member(true); installation itech_private.module_installation_candidate%rowtype; same_request boolean;
begin
  perform 1 from public.itech_workspace where id='main' for update;
  if exists(select 1 from itech_private.replacement_cancellation_candidate where replacement_id=p_cycle) then raise exception 'Ciclo anulado'; end if;
  select * into strict installation from itech_private.module_installation_candidate where cycle_id=p_cycle;
  same_request:=installation.ended_at is not null and installation.ended_at=p_ended_at and installation.ended_by=actor;
  if same_request is not true then
    perform itech_private.end_module_cycle(p_cycle,p_ended_at,actor);
    perform itech_private.module_touch(actor);
  end if;
  return jsonb_build_object('cycleId',p_cycle,'moduleId',installation.module_id,'duplicate',coalesce(same_request,false));
end $$;

-- Consumed by the ledger trigger in the same transaction. This authorizes a
-- serialized replacement without trusting client data or session settings.
create table itech_private.module_replacement_request (
  operation_id uuid primary key,
  actor uuid not null
);
alter table itech_private.module_replacement_request enable row level security;
revoke all on itech_private.module_replacement_request from public,anon,authenticated;

create function itech_private.module_replace(p_operation uuid,p_request jsonb,p_serial text,p_installed_at timestamptz,p_previous_cycle uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid := itech_private.require_module_member(true);
  previous itech_private.module_installation_candidate%rowtype; matching record; result jsonb; cycle uuid; asset uuid;
begin
  if p_request->>'action' is distinct from 'replacement' then raise exception 'Se requiere una operación de reemplazo'; end if;
  perform 1 from public.itech_workspace where id='main' for update;
  if exists(select 1 from itech_private.inventory_operations_v053 where operation_id=p_operation) then
    select i.*,a.serial into matching from itech_private.module_installation_candidate i join itech_private.module_asset_candidate a using(module_id)
      where i.source_operation_id=p_operation;
    if not found or matching.serial is distinct from btrim(p_serial) or matching.installed_at is distinct from p_installed_at
       or matching.previous_cycle_id is distinct from p_previous_cycle then raise exception 'Identificador de operación ya utilizado con otros datos' using errcode='23505'; end if;
    result:=public.itech_inventory_apply(p_operation,p_request); -- verifies actor and full inventory request
    return result||jsonb_build_object('moduleId',matching.module_id);
  end if;
  if p_previous_cycle is not null then
    select * into strict previous from itech_private.module_installation_candidate where cycle_id=p_previous_cycle;
    if previous.printer is distinct from (p_request#>>'{replacement,equipment}') then raise exception 'El módulo retirado pertenece a otro PR'; end if;
    perform itech_private.end_module_cycle(p_previous_cycle,p_installed_at,actor);
  end if;
  insert into itech_private.module_replacement_request(operation_id,actor) values(p_operation,actor);
  result:=public.itech_inventory_apply(p_operation,p_request);
  cycle:=(result->>'replacementId')::uuid;
  asset:=itech_private.link_module_candidate(cycle,p_serial,p_installed_at);
  if asset=previous.module_id then raise exception 'La unidad retirada e instalada debe ser distinta'; end if;
  if exists(select 1 from itech_private.module_installation_candidate where (module_id=asset or printer=p_request#>>'{replacement,equipment}') and cycle_id<>cycle
    and (ended_at is null or ended_at>p_installed_at)) then raise exception 'La unidad o el PR ya tiene una instalación en este intervalo' using errcode='23514'; end if;
  update itech_private.module_installation_candidate set linked_by=actor,previous_cycle_id=p_previous_cycle,source_operation_id=p_operation where cycle_id=cycle;
  return result||jsonb_build_object('moduleId',asset);
end $$;

-- The public inventory RPC and its private implementation already permit reverse.
-- Enforce the cancellation receipt at the ledger insertion, across both entry points.
create function itech_private.guard_module_return()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
  if new.action='replacement' then
    delete from itech_private.module_replacement_request where operation_id=new.operation_id and actor=new.actor;
    if not found then raise exception 'Registra el reemplazo con la serie física de la unidad' using errcode='42501'; end if;
    if exists(select 1 from itech_private.module_installation_candidate i where i.printer=new.request#>>'{replacement,equipment}' and i.ended_at is null)
      then raise exception 'Selecciona el módulo instalado para efectuar el reemplazo'; end if;
  end if;
  if new.reverse_of is not null and exists (
    select 1 from itech_private.inventory_operations_v053 orig
    where orig.operation_id=new.reverse_of and orig.action='replacement'
      and not exists(select 1 from itech_private.replacement_cancellation_candidate c
        where c.replacement_id::text=orig.result->>'replacementId' and c.operation_id=new.operation_id
          and c.kind='physical_return' and c.actor=new.actor and c.reason=new.request->>'reason'
          and c.reference=new.request->>'reference')
  ) then raise exception 'Utiliza la anulación del reemplazo para devolver la unidad' using errcode='42501'; end if;
  return new;
end $$;
create trigger require_module_return before insert on itech_private.inventory_operations_v053
for each row when(new.reverse_of is not null or new.action='replacement') execute function itech_private.guard_module_return();

create function itech_private.module_cancel(p_id uuid,p_operation uuid,p_kind text,p_reason text,p_reference text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid := itech_private.require_module_member(true); reason text:=btrim(p_reason);
  reference_text text:=nullif(btrim(p_reference),''); w public.itech_workspace%rowtype;
  prior itech_private.replacement_cancellation_candidate%rowtype; installation itech_private.module_installation_candidate%rowtype;
  original uuid; replacement jsonb; result jsonb; stamp timestamptz;
begin
  if p_id is null or p_operation is null or p_kind is null or p_kind not in ('documentary','physical_return')
    or length(coalesce(reason,'')) not between 1 and 300 or length(coalesce(reference_text,''))>150 then raise exception 'Solicitud de anulación inválida'; end if;
  if p_kind='physical_return' and reference_text is null then raise exception 'Referencia física requerida'; end if;
  select * into strict w from public.itech_workspace where id='main' for update;
  select * into prior from itech_private.replacement_cancellation_candidate where replacement_id=p_id;
  if found then
    if prior.operation_id=p_operation and prior.actor=actor and prior.kind=p_kind and prior.reason=reason and prior.reference is not distinct from reference_text then
      if prior.kind='physical_return' then select o.result into result from itech_private.inventory_operations_v053 o where o.operation_id=p_operation; end if;
      return jsonb_build_object('replacementId',p_id,'duplicate',true,'revision',w.revision,'inventoryResult',result);
    end if;
    raise exception 'Reemplazo ya anulado' using errcode='23505';
  end if;
  if exists(select 1 from itech_private.inventory_operations_v053 where operation_id=p_operation) then raise exception 'Identificador de operación ya utilizado' using errcode='23505'; end if;
  select r into strict replacement from jsonb_array_elements(w.dataset->'replacement') r where r->>'recordId'=p_id::text;
  original:=nullif(replacement->>'inventoryOperationId','')::uuid;
  if p_kind='physical_return' and not exists(
    select 1 from itech_private.inventory_operations_v053 o where o.operation_id=original
      and o.action='replacement' and o.result->>'replacementId'=p_id::text
      and exists(select 1 from itech_private.inventory_movements_v053 m
        where m.operation_id=o.operation_id and m.kind='replacement' and m.delta=-1 and m.part=replacement->>'stockPart')
  ) then raise exception 'La devolución requiere el retiro original verificable'; end if;
  select * into installation from itech_private.module_installation_candidate where cycle_id=p_id;
  if found then
    if p_kind='physical_return' and exists(select 1 from itech_private.module_installation_candidate other
      where other.module_id=installation.module_id and other.cycle_id<>p_id and other.installed_at>=installation.installed_at)
    then raise exception 'La unidad tiene una instalación posterior; revisa su ubicación física'; end if;
    if installation.ended_at is null then
      stamp:=clock_timestamp();
      perform itech_private.end_module_cycle(p_id,stamp,actor);
    end if;
  end if;
  insert into itech_private.replacement_cancellation_candidate(replacement_id,operation_id,kind,reason,reference,actor)
    values(p_id,p_operation,p_kind,reason,reference_text,actor);
  if p_kind='physical_return' then
    result:=public.itech_inventory_apply(p_operation,jsonb_build_object('action','reverse','reverseOf',original,'reason',reason,'reference',reference_text));
  else
    perform itech_private.module_touch(actor);
  end if;
  return jsonb_build_object('replacementId',p_id,'duplicate',false,'revision',w.revision+1,'inventoryResult',result);
end $$;

-- Invoker wrappers are the PostgREST API. The five corresponding private functions
-- validate active membership and supervisor privileges; no client table access.
create function public.itech_module_state() returns jsonb language sql stable security invoker set search_path=pg_catalog
  as $$ select itech_private.module_state() $$;
create function public.itech_module_link(p_cycle uuid,p_serial text,p_installed_at timestamptz) returns jsonb language sql security invoker set search_path=pg_catalog
  as $$ select itech_private.module_link(p_cycle,p_serial,p_installed_at) $$;
create function public.itech_module_end(p_cycle uuid,p_ended_at timestamptz) returns jsonb language sql security invoker set search_path=pg_catalog
  as $$ select itech_private.module_end(p_cycle,p_ended_at) $$;
create function public.itech_module_replace(p_operation uuid,p_request jsonb,p_serial text,p_installed_at timestamptz,p_previous_cycle uuid default null) returns jsonb language sql security invoker set search_path=pg_catalog
  as $$ select itech_private.module_replace(p_operation,p_request,p_serial,p_installed_at,p_previous_cycle) $$;
create function public.itech_module_cancel(p_id uuid,p_operation uuid,p_kind text,p_reason text,p_reference text) returns jsonb language sql security invoker set search_path=pg_catalog
  as $$ select itech_private.module_cancel(p_id,p_operation,p_kind,p_reason,p_reference) $$;

revoke all on function
  itech_private.require_module_member(boolean),itech_private.guard_module_records(),itech_private.module_touch(uuid),
  itech_private.end_module_cycle(uuid,timestamptz,uuid),itech_private.guard_module_return(),
  itech_private.module_state(),itech_private.module_link(uuid,text,timestamptz),itech_private.module_end(uuid,timestamptz),
  itech_private.module_replace(uuid,jsonb,text,timestamptz,uuid),itech_private.module_cancel(uuid,uuid,text,text,text),
  public.itech_module_state(),public.itech_module_link(uuid,text,timestamptz),public.itech_module_end(uuid,timestamptz),
  public.itech_module_replace(uuid,jsonb,text,timestamptz,uuid),public.itech_module_cancel(uuid,uuid,text,text,text)
from public,anon,authenticated;
grant execute on function
  itech_private.module_state(),itech_private.module_link(uuid,text,timestamptz),itech_private.module_end(uuid,timestamptz),
  itech_private.module_replace(uuid,jsonb,text,timestamptz,uuid),itech_private.module_cancel(uuid,uuid,text,text,text),
  public.itech_module_state(),public.itech_module_link(uuid,text,timestamptz),public.itech_module_end(uuid,timestamptz),
  public.itech_module_replace(uuid,jsonb,text,timestamptz,uuid),public.itech_module_cancel(uuid,uuid,text,text,text)
to authenticated;

notify pgrst, 'reload schema';
commit;
