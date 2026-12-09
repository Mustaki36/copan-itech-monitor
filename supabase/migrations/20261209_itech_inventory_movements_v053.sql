-- COPAN i-TECH MONITOR v0.5.3 | append-only inventory ledger
-- Existing workspace and private record projection retained; no existing stock changed by migration.
lock table public.itech_workspace in share row exclusive mode;

create table itech_private.inventory_operations_v053 (
 operation_id uuid primary key,
 actor uuid,
 action text not null,
 request jsonb not null,
 result jsonb not null,
 target_revision bigint not null,
 dataset_hash text,
 transaction_id text,
 reverse_of uuid references itech_private.inventory_operations_v053(operation_id),
 created_at timestamptz not null default now(),
 unique(reverse_of)
);
create table itech_private.inventory_movements_v053 (
 seq bigint generated always as identity primary key,
 operation_id uuid not null references itech_private.inventory_operations_v053(operation_id),
 line_no integer not null,
 stock_id uuid not null,
 kind text not null,
 part text not null,
 location text not null,
 locker text not null default '',
 drawer text not null default '',
 before_qty bigint not null check(before_qty between 0 and 2147483647),
 delta bigint not null,
 after_qty bigint not null check(after_qty between 0 and 2147483647),
 actor uuid,
 actor_name text not null,
 reason text not null,
 reference text not null default '',
 revision bigint not null,
 occurred_at timestamptz not null default now(),
 related_stock_id uuid,
 unique(operation_id,line_no),
 check(before_qty+delta=after_qty)
);
create index inventory_movements_v053_stock_seq on itech_private.inventory_movements_v053(stock_id,seq desc);
create index inventory_movements_v053_revision_seq on itech_private.inventory_movements_v053(revision,seq desc);
alter table itech_private.inventory_operations_v053 enable row level security;
alter table itech_private.inventory_movements_v053 enable row level security;
revoke all on itech_private.inventory_operations_v053,itech_private.inventory_movements_v053 from public,anon,authenticated;

create function itech_private.qty_v053(s text) returns bigint
language plpgsql immutable set search_path=pg_catalog as $$
declare q bigint;
begin
 if s is null or s !~ '^[0-9]{1,10}$' then raise exception 'Cantidad inválida: usa un entero no negativo'; end if;
 q:=s::bigint;
 if q>2147483647 then raise exception 'Cantidad fuera del rango permitido'; end if;
 return q;
end $$;
create function itech_private.key_v053(x jsonb) returns text
language sql immutable set search_path=pg_catalog as $$
 select jsonb_build_array(upper(btrim(coalesce(x->>'part',''))),lower(btrim(coalesce(x->>'location',''))),
 lower(btrim(coalesce(x->>'locker',''))),
 case when btrim(coalesce(x->>'locationDetail','')) ~ '^[0-9]+$' then coalesce(nullif(ltrim(btrim(x->>'locationDetail'),'0'),''),'0') else lower(btrim(coalesce(x->>'locationDetail',''))) end)::text
$$;
revoke all on function itech_private.qty_v053(text),itech_private.key_v053(jsonb) from public,anon,authenticated;

-- Record the opening balance as observed, not a fabricated historical purchase.
do $$
declare w record; x jsonb; op uuid; q bigint;
begin
 select id,dataset,revision into strict w from public.itech_workspace where id='main';
 if exists(select 1 from jsonb_array_elements(w.dataset->'inventory') i group by itech_private.key_v053(i) having count(*)>1) then
  raise exception 'Duplicate stock locations require reconciliation before migration';
 end if;
 for x in select value from jsonb_array_elements(w.dataset->'inventory') loop
  if nullif(x->>'recordId','') is null or btrim(coalesce(x->>'part',''))='' or btrim(coalesce(x->>'location',''))='' then raise exception 'Incomplete inventory baseline'; end if;
  q:=itech_private.qty_v053(x->>'quantity');op:=gen_random_uuid();
  insert into itech_private.inventory_operations_v053(operation_id,action,request,result,target_revision)
  values(op,'opening','{}',jsonb_build_object('revision',w.revision),w.revision);
  insert into itech_private.inventory_movements_v053(operation_id,line_no,stock_id,kind,part,location,locker,drawer,before_qty,delta,after_qty,actor_name,reason,reference,revision)
  values(op,1,(x->>'recordId')::uuid,'opening',x->>'part',x->>'location',coalesce(x->>'locker',''),coalesce(x->>'locationDetail',''),0,q,q,'No acreditado (migración)','Saldo inicial observado; historial previo conservado','MIGRACION-V053',w.revision);
 end loop;
end $$;

create function itech_private.inventory_apply_v053(p_operation_id uuid,p_request jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
 actor_id uuid:=auth.uid(); actor_label text; action_name text; reason_text text; ref_text text;
 w record; prior record; inv jsonb; replacements jsonb; working jsonb; changes jsonb:='[]'; entry jsonb; item jsonb; item_before jsonb;
 id uuid; dest uuid; reverse_id uuid; related uuid; replacement_id uuid; rpl jsonb; printer jsonb; x record; orig record;
 qty bigint; q_before bigint; q_after bigint; d bigint; idx integer; line_num integer:=0; archive_change boolean; current_archived boolean;
 stamp timestamptz:=now(); stamp_text text; result_data jsonb; lines_data jsonb:='[]'; new_revision bigint;
 part_text text; location_text text; locker_text text; drawer_text text;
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
  if part_text='' or length(part_text)>80 then raise exception 'Número de parte inválido'; end if;
  if location_text in ('Storage · Módulo 1','Storage · Módulo 2') then
   if drawer_text='' or length(drawer_text)>40 or locker_text<>'' then raise exception 'Indica una gaveta válida para Storage'; end if;
  elsif location_text='Piso de producción · Locker' then
   if locker_text not in ('Labelling','PKG Single Swab') or drawer_text<>'' then raise exception 'Selecciona un locker válido'; end if;
  else raise exception 'Ubicación no admitida'; end if;
  item:=jsonb_build_object('part',part_text,'location',location_text,'locker',locker_text,'locationDetail',drawer_text);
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
end $$;

create function itech_private.inventory_guard_v053() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
 if new.dataset->'inventory' is distinct from old.dataset->'inventory'
 or exists(select 1 from jsonb_array_elements(new.dataset->'replacement') n where not exists(select 1 from jsonb_array_elements(old.dataset->'replacement') o where o->>'recordId'=n->>'recordId'))
 or exists(select 1 from jsonb_array_elements(old.dataset->'replacement') o where o ? 'inventoryOperationId' and not exists(select 1 from jsonb_array_elements(new.dataset->'replacement') n where n=o))
 then
  if not exists(select 1 from itech_private.inventory_operations_v053 o where o.target_revision=new.revision and o.actor=auth.uid() and o.actor=new.updated_by and o.transaction_id=pg_current_xact_id()::text and o.dataset_hash=md5(new.dataset::text)) then
   raise exception 'Actualiza la aplicación y usa Movimientos de inventario; la edición directa no está permitida' using errcode='42501';
  end if;
 end if;
 return new;
end $$;
-- The existing BEFORE trigger normalizes record IDs and persists individual records first.
create trigger zz_itech_inventory_guard_v053 before update of dataset on public.itech_workspace
for each row execute function itech_private.inventory_guard_v053();

create function itech_private.inventory_history_v053(p_before bigint,p_limit integer,p_max_revision bigint,p_stock_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor_id uuid:=auth.uid(); result_data jsonb; max_rows integer:=greatest(1,least(coalesce(p_limit,100),250));
begin
 if actor_id is null or not exists(select 1 from public.itech_members where user_id=actor_id and active) then raise exception 'Acceso no autorizado' using errcode='42501'; end if;
 with page as (
  select m.seq,m.operation_id,m.stock_id,m.kind,m.part,m.location,m.locker,m.drawer,m.before_qty,m.delta,m.after_qty,m.actor_name,m.reason,m.reference,m.revision,m.occurred_at,m.related_stock_id,o.reverse_of,
  exists(select 1 from itech_private.inventory_operations_v053 r where r.reverse_of=m.operation_id and (p_max_revision is null or r.target_revision<=p_max_revision)) as reversed
  from itech_private.inventory_movements_v053 m join itech_private.inventory_operations_v053 o using(operation_id)
  where (p_before is null or m.seq<p_before) and (p_max_revision is null or m.revision<=p_max_revision) and (p_stock_id is null or m.stock_id=p_stock_id)
  order by m.seq desc limit max_rows
 )
 select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(page) order by seq desc),'[]'::jsonb),'next',case when count(*)=max_rows then min(seq) else null end) into result_data from page;
 return result_data;
end $$;

-- Public wrappers are INVOKER; privileged functions live in a non-exposed schema and check membership.
create function public.itech_inventory_apply(p_operation_id uuid,p_request jsonb) returns jsonb
language sql security invoker set search_path=pg_catalog as $$ select itech_private.inventory_apply_v053(p_operation_id,p_request) $$;
create function public.itech_inventory_history(p_before bigint default null,p_limit integer default 100,p_max_revision bigint default null,p_stock_id uuid default null) returns jsonb
language sql security invoker set search_path=pg_catalog as $$ select itech_private.inventory_history_v053(p_before,p_limit,p_max_revision,p_stock_id) $$;
revoke all on function itech_private.inventory_guard_v053(),itech_private.inventory_apply_v053(uuid,jsonb),itech_private.inventory_history_v053(bigint,integer,bigint,uuid),public.itech_inventory_apply(uuid,jsonb),public.itech_inventory_history(bigint,integer,bigint,uuid) from public,anon,authenticated;
grant execute on function itech_private.inventory_apply_v053(uuid,jsonb),itech_private.inventory_history_v053(bigint,integer,bigint,uuid),public.itech_inventory_apply(uuid,jsonb),public.itech_inventory_history(bigint,integer,bigint,uuid) to authenticated;
notify pgrst,'reload schema';


-- Transactional acceptance: run in an exception subtransaction, leave no synthetic inventory/ledger rows.
-- If no active member exists on a fresh installation, authenticated acceptance remains pending.
do $$
declare
 u uuid; a uuid; b uuid; op uuid; transfer_op uuid; repl_op uuid; req jsonb; r jsonb; snap jsonb; before_data jsonb; before_rev bigint; before_ops bigint; before_moves bigint; p text; pr text; failed boolean; stamp text;
begin
 select user_id into u from public.itech_members where active order by user_id limit 1;
 if u is null then raise notice 'QA skipped: no active member'; return; end if;
 select dataset,revision into before_data,before_rev from public.itech_workspace where id='main';
 select count(*) into before_ops from itech_private.inventory_operations_v053;
 select count(*) into before_moves from itech_private.inventory_movements_v053;
 begin
  perform set_config('request.jwt.claim.sub',u::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  if auth.uid() is distinct from u then raise exception 'QA: authenticated context unavailable'; end if;
  p:='QA-'||gen_random_uuid()::text;op:=gen_random_uuid();
  req:=jsonb_build_object('action','new','part',p,'location','Storage · Módulo 1','drawer','001','quantity','10','reason','Prueba transaccional');
  r:=public.itech_inventory_apply(op,req);a:=(r->'balances'->0->>'stockId')::uuid;
  if (r->'balances'->0->>'after')::int<>10 then raise exception 'QA new'; end if;
  r:=public.itech_inventory_apply(op,req);
  if r->>'duplicate'<>'true' or (r->'balances'->0->>'after')::int<>10 then raise exception 'QA idempotency'; end if;
  failed:=false;begin perform public.itech_inventory_apply(op,req||'{"quantity":"20"}'::jsonb);exception when unique_violation then failed:=true;end;
  if not failed then raise exception 'QA duplicate UUID with different payload accepted'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),req||'{"drawer":"1"}'::jsonb);exception when raise_exception then failed:=true;end;
  if not failed then raise exception 'QA duplicate physical location accepted'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','receive','recordId',a,'quantity','5','reason','Compra recibida','reference','QA-PO1'));
  if (r->'balances'->0->>'after')::int<>15 then raise exception 'QA receive 5'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','receive','recordId',a,'quantity','3','reason','Compra recibida','reference','QA-PO2'));
  if (r->'balances'->0->>'after')::int<>18 then raise exception 'QA cumulative receive'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','receive','recordId',a,'quantity','1','reason','Compra recibida'));exception when raise_exception then failed:=true;end;
  if not failed then raise exception 'QA purchase without reference accepted'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','new','part',p,'location','Storage · Módulo 2','drawer','02','quantity','0','reason','QA destination'));
  b:=(r->'balances'->0->>'stockId')::uuid;transfer_op:=gen_random_uuid();
  r:=public.itech_inventory_apply(transfer_op,jsonb_build_object('action','transfer','recordId',a,'destinationId',b,'quantity','4','reason','QA transfer'));
  if jsonb_array_length(r->'balances')<>2 or (r->'balances'->0->>'after')::int<>14 or (r->'balances'->1->>'after')::int<>4 then raise exception 'QA atomic transfer'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','reverse','reverseOf',transfer_op,'reason','QA reverse'));
  if (r->'balances'->0->>'after')::int<>18 or (r->'balances'->1->>'after')::int<>0 then raise exception 'QA reversal'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','reverse','reverseOf',transfer_op,'reason','QA duplicate reverse'));exception when raise_exception then failed:=true;end;
  if not failed then raise exception 'QA duplicate reversal accepted'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','withdraw','recordId',a,'quantity','19','reason','QA insufficient'));exception when raise_exception then failed:=true;end;
  if not failed then raise exception 'QA negative inventory accepted'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','adjust','recordId',a,'quantity','17','expected','10','reason','QA stale count'));exception when raise_exception then failed:=true;end;
  if not failed then raise exception 'QA stale count accepted'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','adjust','recordId',a,'quantity','17','expected','18','reason','QA count'));
  if (r->'balances'->0->>'after')::int<>17 then raise exception 'QA adjust'; end if;
  select coalesce(x->>'updatedAt',x->>'date') into stamp from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'inventory') x where x->>'recordId'=b::text;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','edit','recordId',b,'part',p,'location','Storage · Módulo 2','drawer','03','expectedUpdatedAt',stamp,'reason','QA correction'));
  if (r->'balances'->0->>'after')::int<>0 or r->'balances'->0->>'drawer'<>'03' then raise exception 'QA metadata correction'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','archive','recordId',b,'reason','QA archive'));
  if not exists(select 1 from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'inventory') x where x->>'recordId'=b::text and x->>'archived'='true') then raise exception 'QA archive'; end if;
  r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','reactivate','recordId',b,'reason','QA reactivate'));
  if exists(select 1 from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'inventory') x where x->>'recordId'=b::text and x->>'archived'='true') then raise exception 'QA reactivate'; end if;
  select x->>'machine' into pr from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'printer') x where btrim(coalesce(x->>'ris',''))<>'' limit 1;
  if pr is not null then
   repl_op:=gen_random_uuid();
   r:=public.itech_inventory_apply(repl_op,jsonb_build_object('action','replacement','recordId',a,'reason','QA replacement','reference','QA-REPL','replacement',jsonb_build_object('equipment',pr,'old','QA-OLD','new','QA-NEW','tech','QA','installedOn',(now() at time zone 'America/Puerto_Rico')::date::text)));
   if (r->'balances'->0->>'after')::int<>16 or not exists(select 1 from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'replacement') x where x->>'inventoryOperationId'=repl_op::text) then raise exception 'QA replacement atomicity'; end if;
   r:=public.itech_inventory_apply(gen_random_uuid(),jsonb_build_object('action','reverse','reverseOf',repl_op,'reason','QA verified physical return','reference','QA-RETURN'));
   if (r->'balances'->0->>'after')::int<>17 or not exists(select 1 from public.itech_workspace w cross join lateral jsonb_array_elements(w.dataset->'replacement') x where x->>'inventoryOperationId'=repl_op::text) then raise exception 'QA return retains replacement'; end if;
  end if;
  failed:=false;begin update public.itech_workspace set dataset=jsonb_set(dataset,'{inventory,0,quantity}','"999"'::jsonb),revision=revision+1,updated_by=u where id='main';exception when insufficient_privilege then failed:=true;end;
  if not failed then raise exception 'QA bypass accepted'; end if;
  r:=public.itech_inventory_history(null,250,null,a);
  if jsonb_array_length(r->'rows')<5 or exists(select 1 from jsonb_array_elements(r->'rows') x where x->>'stock_id'<>a::text) then raise exception 'QA history filter'; end if;
  perform set_config('request.jwt.claim.sub','',true);perform set_config('request.jwt.claims','{}',true);
  failed:=false;begin perform public.itech_inventory_history(null,100,null,null);exception when insufficient_privilege then failed:=true;end;
  if not failed then raise exception 'QA anonymous history allowed'; end if;
  failed:=false;begin perform public.itech_inventory_apply(gen_random_uuid(),req);exception when insufficient_privilege then failed:=true;end;
  if not failed then raise exception 'QA anonymous write allowed'; end if;
  raise exception using errcode='P7701',message='QA checks passed; revert all fixture writes';
 exception when sqlstate 'P7701' then null;
 end;
 if not exists(select 1 from public.itech_workspace where id='main' and dataset=before_data and revision=before_rev) or (select count(*) from itech_private.inventory_operations_v053)<>before_ops or (select count(*) from itech_private.inventory_movements_v053)<>before_moves then raise exception 'QA rollback failed';end if;
 raise notice 'QA PASS: movement operations, duplicate protection, nonnegative balances, stale count, transfers, reversals, linked replacement if PR available, access and rollback';
end $$;
