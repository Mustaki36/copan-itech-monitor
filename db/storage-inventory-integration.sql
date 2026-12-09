-- Apply only after category catalog and mutations; verify current production function has not drifted.
CREATE OR REPLACE FUNCTION itech_private.inventory_apply_v053(p_operation_id uuid, p_request jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare
 actor_id uuid:=auth.uid(); actor_label text; action_name text; reason_text text; ref_text text;
 w record; prior record; inv jsonb; replacements jsonb; working jsonb; changes jsonb:='[]'; entry jsonb; item jsonb; item_before jsonb;
 id uuid; dest uuid; reverse_id uuid; related uuid; replacement_id uuid; rpl jsonb; printer jsonb; x record; orig record;
 qty bigint; q_before bigint; q_after bigint; d bigint; idx integer; line_num integer:=0; archive_change boolean; current_archived boolean;
 stamp timestamptz:=now(); stamp_text text; result_data jsonb; lines_data jsonb:='[]'; new_revision bigint;
 storage_row record; part_category_name text; part_text text; location_text text; locker_text text; drawer_text text;
begin
 if actor_id is null then raise exception 'Acceso no autorizado' using errcode='42501'; end if;
 select display_name into actor_label from public.itech_members where user_id=actor_id and active;
 if not found then raise exception 'Cuenta no autorizada' using errcode='42501'; end if;
 actor_label:=coalesce(nullif(actor_label,''),'Usuario autorizado');
 if p_operation_id is null or jsonb_typeof(p_request) is distinct from 'object' or octet_length(p_request::text)>16000 then raise exception 'Solicitud inválida'; end if;
 action_name:=p_request->>'action';reason_text:=btrim(coalesce(p_request->>'reason',''));ref_text:=btrim(coalesce(p_request->>'reference',''));
 if action_name is null or action_name not in ('receive','withdraw','transfer','adjust','new','edit','archive','reactivate','reverse','replacement') then raise exception 'Operación no admitida'; end if;
 if reason_text='' or length(reason_text)>300 or length(ref_text)>150 then raise exception 'Indica un motivo válido (hasta 300 caracteres) y referencia de hasta 150'; end if;
 if action_name='receive' and lower(reason_text) like 'compra%' and ref_text='' then raise exception 'La recepción de compra requiere referencia de PO o recibo'; end if;
 -- Serialize all movement writes against the canonical workspace revision. Re-read the latest committed balance.
 select ws.dataset,ws.revision into strict w from public.itech_workspace ws where ws.id='main' for update;
 select * into prior from itech_private.inventory_operations_v053 where operation_id=p_operation_id;
 if found then
  if prior.actor is distinct from actor_id or prior.request is distinct from p_request then raise exception 'Identificador de operación ya utilizado con otros datos' using errcode='23505'; end if;
  return prior.result||jsonb_build_object('duplicate',true);
 end if;
 inv:=w.dataset->'inventory';replacements:=w.dataset->'replacement';new_revision:=w.revision+1;
 stamp_text:=to_char(stamp at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
 if action_name in ('new','edit') then
  part_text:=upper(btrim(coalesce(p_request->>'part','')));location_text:=btrim(coalesce(p_request->>'location',''));
  locker_text:=btrim(coalesce(p_request->>'locker',''));drawer_text:=upper(btrim(coalesce(p_request->>'drawer','')));
  if length(coalesce(p_request->>'category',''))>80 or length(coalesce(p_request->>'description',''))>200 then raise exception 'Descripción o categoría demasiado larga'; end if;
  if part_text='' or length(part_text)>80 then raise exception 'Número de parte inválido'; end if;
  if location_text in ('Storage · Módulo 1','Storage · Módulo 2') then
   if drawer_text='' or length(drawer_text)>40 or locker_text<>'' then raise exception 'Indica una gaveta válida para Storage'; end if;
  elsif location_text='Piso de producción · Locker' then
   if locker_text not in ('Labelling','PKG Single Swab') or drawer_text<>'' then raise exception 'Selecciona un locker válido'; end if;
  else
   if location_text='' or length(location_text)>120 or length(locker_text)>80 or length(drawer_text)>40 then raise exception 'Ubicación inválida'; end if;
  end if;
  item:=jsonb_build_object('part',part_text,'location',location_text,'locker',locker_text,'locationDetail',drawer_text)||case when p_request ? 'category' then jsonb_build_object('category',btrim(p_request->>'category')) else '{}'::jsonb end||case when p_request ? 'description' then jsonb_build_object('description',btrim(p_request->>'description')) else '{}'::jsonb end;
  if p_request ? 'categoryId' then
   if nullif(p_request->>'categoryId','') is null then
    item:=item||jsonb_build_object('categoryId',null);
   else
    perform pg_advisory_xact_lock(6092026);
    select c.name into part_category_name from public.itech_categories c where c.id=(p_request->>'categoryId')::uuid and not c.archived;
    if not found then raise exception 'Categoría activa no encontrada'; end if;
    item:=item||jsonb_build_object('categoryId',(p_request->>'categoryId')::uuid,'category',part_category_name);
   end if;
  end if;
  if p_request ? 'storageLocationId' then
   if nullif(p_request->>'storageLocationId','') is null then
    item:=item||jsonb_build_object('storageLocationId',null);
   else
    perform pg_advisory_xact_lock(6092027);
    select l.id,l.code,l.module,l.slot into storage_row from public.itech_storage_locations l where l.id=(p_request->>'storageLocationId')::uuid and l.status='active';
    if not found then raise exception 'Ubicación física no verificada o fuera de servicio';end if;
    if location_text is distinct from ('Storage · Módulo '||storage_row.module) or drawer_text is distinct from storage_row.slot::text then raise exception 'Ubicación física no coincide con módulo y gaveta';end if;
    item:=item||jsonb_build_object('storageLocationId',storage_row.id,'storageCode',storage_row.code);
   end if;
  elsif action_name='edit' then
   select value into item_before from jsonb_array_elements(inv) where value->>'recordId'=p_request->>'recordId';
   if item_before->>'storageLocationId' is not null and (item_before->>'location' is distinct from location_text or item_before->>'locationDetail' is distinct from drawer_text) then raise exception 'Actualiza la asociación física al cambiar ubicación';end if;
  end if;
  if action_name='new' then
   qty:=itech_private.qty_v053(p_request->>'quantity');id:=gen_random_uuid();
   if exists(select 1 from jsonb_array_elements(inv) a where itech_private.key_v053(a)=itech_private.key_v053(item)) then raise exception 'El SP ya existe en esa ubicación; usa Recibir módulos o Reactivar'; end if;
   inv:=inv||jsonb_build_array(item||jsonb_build_object('recordId',id,'quantity','0','date',stamp_text,'history','[]'::jsonb));
   changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',qty));
  else
   id:=(p_request->>'recordId')::uuid;
   select value into item_before from jsonb_array_elements(inv) where value->>'recordId'=id::text;
   if not found or coalesce(item_before->>'archived','false')='true' then raise exception 'Ubicación activa no encontrada'; end if;
   if (p_request->>'expectedUpdatedAt') is distinct from coalesce(item_before->>'updatedAt',item_before->>'date') then raise exception 'El registro cambió; vuelve a abrirlo'; end if;
   if exists(select 1 from jsonb_array_elements(inv) a where a->>'recordId'<>id::text and itech_private.key_v053(a)=itech_private.key_v053(item)) then raise exception 'La ubicación del SP ya existe'; end if;
   if (item_before||item)=item_before then raise exception 'No hay datos que corregir'; end if;
   changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',0,'metadata',item));
  end if;
 elsif action_name='reverse' then
  reverse_id:=(p_request->>'reverseOf')::uuid;
  select * into orig from itech_private.inventory_operations_v053 where operation_id=reverse_id;
  if not found or orig.action not in ('receive','withdraw','transfer','adjust','new','replacement') then raise exception 'Este movimiento no admite reversión'; end if;
  if exists(select 1 from itech_private.inventory_operations_v053 where reverse_of=reverse_id) then raise exception 'El movimiento ya fue revertido'; end if;
  if orig.action='replacement' and ref_text='' then raise exception 'La reversión de retiro por reemplazo requiere referencia de devolución física'; end if;
  for x in select stock_id,delta,related_stock_id from itech_private.inventory_movements_v053 where operation_id=reverse_id order by line_no loop
   changes:=changes||jsonb_build_array(jsonb_build_object('id',x.stock_id,'delta',-x.delta,'related',x.related_stock_id));
  end loop;
  if jsonb_array_length(changes)=0 then raise exception 'Movimiento original sin líneas'; end if;
 else
  id:=(p_request->>'recordId')::uuid;
  select value into item from jsonb_array_elements(inv) where value->>'recordId'=id::text;
  if not found then raise exception 'Ubicación no encontrada'; end if;
  q_before:=itech_private.qty_v053(item->>'quantity');
  current_archived:=coalesce(item->>'archived','false')='true';
  if action_name='archive' then
   if current_archived or q_before<>0 then raise exception 'Solo se puede archivar una ubicación activa con saldo cero'; end if;
   changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',0,'archive',true));
  elsif action_name='reactivate' then
   if not current_archived then raise exception 'La ubicación ya está activa'; end if;
   changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',0,'archive',false));
  else
   if current_archived then raise exception 'Reactiva la ubicación antes de registrar movimientos'; end if;
   if action_name='adjust' then
    qty:=itech_private.qty_v053(p_request->>'quantity');
    if itech_private.qty_v053(p_request->>'expected')<>q_before then raise exception 'El saldo cambió; vuelve a contar y confirma el ajuste'; end if;
    if qty=q_before then raise exception 'El conteo coincide; no hay ajuste que registrar'; end if;
    changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',qty-q_before));
   elsif action_name='replacement' then
    rpl:=p_request->'replacement';
    if jsonb_typeof(rpl) is distinct from 'object' then raise exception 'Datos de reemplazo inválidos'; end if;
    if btrim(coalesce(rpl->>'equipment',''))='' or btrim(coalesce(rpl->>'old',''))='' or btrim(coalesce(rpl->>'new',''))='' or btrim(coalesce(rpl->>'tech',''))='' then raise exception 'Completa equipo, módulos y técnico'; end if;
    if length(rpl->>'old')>200 or length(rpl->>'new')>200 or length(rpl->>'tech')>120 then raise exception 'Datos del reemplazo demasiado largos'; end if;
    if coalesce(rpl->>'installedOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or (rpl->>'installedOn')::date>(now() at time zone 'America/Puerto_Rico')::date then raise exception 'Fecha de instalación inválida'; end if;
    select value into printer from jsonb_array_elements(w.dataset->'printer') where value->>'machine'=rpl->>'equipment';
    if not found or btrim(coalesce(printer->>'ris',''))='' then raise exception 'Selecciona un PR con RIS asignado'; end if;
    replacement_id:=gen_random_uuid();
    rpl:=jsonb_build_object('recordId',replacement_id,'inventoryOperationId',p_operation_id,'equipment',printer->>'machine','risAtEvent',printer->>'ris','old',btrim(rpl->>'old'),'new',btrim(rpl->>'new'),'tech',btrim(rpl->>'tech'),'installedOn',rpl->>'installedOn','stockPart',item->>'part','stockSource',jsonb_build_array(item->>'part',item->>'location',coalesce(item->>'locker',''),coalesce(item->>'locationDetail',''))::text,'date',stamp_text);
    replacements:=replacements||jsonb_build_array(rpl);
    changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',-1));
   else
    qty:=itech_private.qty_v053(p_request->>'quantity');
    if qty<1 then raise exception 'La cantidad del movimiento debe ser positiva'; end if;
    if action_name='receive' then changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',qty));
    elsif action_name='withdraw' then changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',-qty));
    elsif action_name='transfer' then
     dest:=(p_request->>'destinationId')::uuid;
     if dest is null or dest=id then raise exception 'Selecciona otra ubicación'; end if;
     select value into item_before from jsonb_array_elements(inv) where value->>'recordId'=dest::text;
     if not found or coalesce(item_before->>'archived','false')='true' or upper(btrim(item_before->>'part'))<>upper(btrim(item->>'part')) then raise exception 'El destino debe ser una ubicación activa del mismo SP'; end if;
     changes:=jsonb_build_array(jsonb_build_object('id',id,'delta',-qty,'related',dest),jsonb_build_object('id',dest,'delta',qty,'related',id));
    end if;
   end if;
  end if;
 end if;
 -- Build all effects in memory before persisting any of them.
 for entry in select value from jsonb_array_elements(changes) loop
  id:=(entry->>'id')::uuid;d:=(entry->>'delta')::bigint;related:=(entry->>'related')::uuid;
  select value,(ordinality-1)::integer into item,idx from jsonb_array_elements(inv) with ordinality where value->>'recordId'=id::text;
  if not found then raise exception 'Registro no encontrado'; end if;
  current_archived:=coalesce(item->>'archived','false')='true';
  if current_archived and action_name<>'reactivate' then raise exception 'La ubicación está archivada'; end if;
  q_before:=itech_private.qty_v053(item->>'quantity');q_after:=q_before+d;
  if q_after<0 then raise exception 'Existencias insuficientes; no se registró el movimiento'; end if;
  if q_after>2147483647 then raise exception 'La cantidad resultante excede el rango permitido'; end if;
  item_before:=item;item:=item||coalesce(entry->'metadata','{}'::jsonb)||jsonb_build_object('quantity',q_after::text,'updatedAt',stamp_text);
  if entry ? 'archive' then archive_change:=(entry->>'archive')::boolean;item:=item||jsonb_build_object('archived',archive_change);end if;
  item:=jsonb_set(item,'{history}',(case when jsonb_typeof(item_before->'history')='array' then item_before->'history' else '[]'::jsonb end)||jsonb_build_array(jsonb_build_object('changedAt',stamp_text,'previous',item_before-'history','reason',reason_text,'operationId',p_operation_id,'actor',actor_label)),true);
  inv:=jsonb_set(inv,array[idx::text],item,false);
  line_num:=line_num+1;
  lines_data:=lines_data||jsonb_build_array(jsonb_build_object('line',line_num,'stockId',id,'part',item->>'part','location',item->>'location','locker',coalesce(item->>'locker',''),'drawer',coalesce(item->>'locationDetail',''),'before',q_before,'delta',d,'after',q_after,'related',related));
 end loop;
 working:=jsonb_set(jsonb_set(w.dataset,'{inventory}',inv),'{replacement}',replacements);
 result_data:=jsonb_build_object('operationId',p_operation_id,'revision',new_revision,'action',action_name,'balances',lines_data,'replacementId',replacement_id,'duplicate',false);
 -- The guard accepts only an operation written in this very transaction by this authenticated member.
 insert into itech_private.inventory_operations_v053(operation_id,actor,action,request,result,target_revision,dataset_hash,transaction_id,reverse_of)
 values(p_operation_id,actor_id,action_name,p_request,result_data,new_revision,md5(working::text),pg_current_xact_id()::text,reverse_id);
 for entry in select value from jsonb_array_elements(lines_data) loop
  insert into itech_private.inventory_movements_v053(operation_id,line_no,stock_id,kind,part,location,locker,drawer,before_qty,delta,after_qty,actor,actor_name,reason,reference,revision,occurred_at,related_stock_id)
  values(p_operation_id,(entry->>'line')::int,(entry->>'stockId')::uuid,action_name,entry->>'part',entry->>'location',entry->>'locker',entry->>'drawer',(entry->>'before')::bigint,(entry->>'delta')::bigint,(entry->>'after')::bigint,actor_id,actor_label,reason_text,ref_text,new_revision,stamp,(entry->>'related')::uuid);
 end loop;
 update public.itech_workspace ws set dataset=working,revision=new_revision,updated_at=stamp,updated_by=actor_id where ws.id='main' and ws.revision=w.revision;
 if not found then raise exception 'No se pudo confirmar la revisión'; end if;
 return result_data;
end $function$
;
