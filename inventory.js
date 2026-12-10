/* COPAN i-TECH MONITOR v0.5.3 | Inventory Movement Control */
(function(){
'use strict';
const $=id=>document.getElementById(id);
const root=$('imc-list'), editor=$('imc-editor'), history=$('imc-history'), info=$('imc-info'), search=$('imc-search'), archived=$('imc-archived'), add=$('imc-add'), recover=$('imc-recover');
const api=()=>window.__itechInventoryAPI;
const ctx=()=>api()?.context()||null;
const kinds={opening:'Saldo de apertura',receive:'Recepción',withdraw:'Retiro',transfer:'Transferencia',adjust:'Ajuste físico',new:'Registrar nueva pieza / ubicación',edit:'Corrección de datos',archive:'Archivado',reactivate:'Reactivado',reverse:'Reversión',replacement:'Retiro por reemplazo'};
const labelOf=x=>[x.part,x.category,x.description,x.location,x.locker||x.locationDetail&&'Gaveta '+x.locationDetail].filter(Boolean).join(' · ');
const isArchived=x=>String(x.archived)==='true';
const el=(t,txt,cls)=>{const n=document.createElement(t);if(txt!=null)n.textContent=txt;if(cls)n.className=cls;return n};
function button(text,fn,cls=''){const b=el('button',text,cls);b.type='button';b.onclick=fn;return b}
const receiveEntry=button('Recibir mercancía',()=>openReceiptPicker(),'imc-primary');add.textContent='＋ Registrar nueva pieza';add.after(receiveEntry);receiveEntry.disabled=true;
function field(name,title,type,value='',required=false,extra={}){
 const wrap=el('label',title),i=el('input');i.name=name;i.type=type;i.value=value??'';i.required=required;
 for(const [k,v] of Object.entries(extra))i.setAttribute(k,String(v));wrap.append(i);return {wrap,i};
}
function selectField(name,title,options,selected='',required=true){
 const wrap=el('label',title),i=el('select');i.name=name;i.required=required;
 for(const [value,caption] of options)i.add(new Option(caption,value));i.value=selected;wrap.append(i);return {wrap,i};
}
function status(msg,kind=''){info.textContent=msg;info.dataset.kind=kind}
let storageRows=[];const storageFilter=el('select');storageFilter.setAttribute('aria-label','Filtrar módulo y gaveta');root.before(storageFilter);storageFilter.add(new Option('Todas las ubicaciones',''));storageFilter.onchange=renderInventory;
let filterCatalog=[],filterCatalogOwner=null,filterCatalogBusy=false;
async function loadFilterCatalog(){const o=ctx()?.owner;if(!o||filterCatalogBusy)return;filterCatalogBusy=true;try{const rows=await window.__itechStorageAPI.list();if(ctx()?.owner!==o)return;filterCatalog=rows;filterCatalogOwner=o;renderInventory()}catch(e){console.warn('Storage catalog unavailable',e)}finally{filterCatalogBusy=false}}
function refreshStorageFilter(c){const old=storageFilter.value;const locations=new Map();const add=(m,d)=>{if(!m)return;if(!locations.has(m))locations.set(m,new Set());if(d!==undefined&&d!==null&&String(d)!=='')locations.get(m).add(String(d))};for(const x of c.inventory)if(archived.checked||!isArchived(x))add(x.location,x.locationDetail);if(filterCatalogOwner===c.owner)for(const r of filterCatalog)if(archived.checked||r.status!=='archived')add('Storage · Módulo '+r.module,r.slot);const sort=(a,b)=>a.localeCompare(b,undefined,{numeric:true});storageFilter.replaceChildren(new Option('Todas las ubicaciones',''));for(const m of [...locations.keys()].sort(sort)){storageFilter.add(new Option(m,JSON.stringify([m])));for(const d of [...locations.get(m)].sort(sort))storageFilter.add(new Option(m+' / Gaveta '+d,JSON.stringify([m,d])))}if([...storageFilter.options].some(x=>x.value===old))storageFilter.value=old}
let catalogLastAttempt=0,catalogSession=null;
function checkFilterCatalog(){const o=ctx()?.owner;if(o!==catalogSession){catalogSession=o;filterCatalog=[];filterCatalogOwner=null;catalogLastAttempt=0}if(o&&!$('p-inventory').hidden&&Date.now()-catalogLastAttempt>=60000&&!filterCatalogBusy){catalogLastAttempt=Date.now();loadFilterCatalog()}}
setInterval(checkFilterCatalog,1000);
window.addEventListener('itech-storage-changed',()=>{catalogLastAttempt=0;checkFilterCatalog()});
function storageMatches(x){if(!storageFilter.value)return true;const [m,d]=JSON.parse(storageFilter.value);return x.location===m&&(d===undefined||String(x.locationDetail)===String(d))}let categoryRows=[];const filter=el('select');filter.setAttribute('aria-label','Filtrar por categoría');const filterLabel=el('label','Categoría y subcategorías');filterLabel.append(filter);search.closest('label')?.after(filterLabel);if(!filter.isConnected)root.before(filterLabel);filter.add(new Option('Todas las categorías',''));filter.onchange=()=>renderInventory();
function categoryPath(c){const names=[],seen=new Set();while(c&&!seen.has(c.id)){seen.add(c.id);names.unshift(c.name);c=categoryRows.find(x=>x.id===c.parent_id)}return names.join(' / ')}
function matchesCategory(x,id){if(!id)return true;if(id==='legacy')return !x.categoryId;let c=x.categoryId,seen=new Set();while(c&&!seen.has(c)){if(c===id)return true;seen.add(c);c=categoryRows.find(y=>y.id===c)?.parent_id}return false}
async function refreshCategories(){const o=ctx()?.owner;if(!o)return;try{const rows=await window.__itechCategoryAPI.list();if(ctx()?.owner!==o)return;categoryRows=rows;const old=filter.value;filter.replaceChildren(new Option('Todas las categorías',''),new Option('Sin categoría asignada','legacy'));for(const c of rows)filter.add(new Option(categoryPath(c)+(c.archived?' (archivada)':''),c.id));filter.value=Array.from(filter.options).some(x=>x.value===old)?old:'';renderInventory()}catch(e){status('Filtro de categorías no disponible: '+e.message,'error')}}
setInterval(()=>{if(!$('p-inventory').hidden)refreshCategories()},9000);let formState=null,submitting=false,historyState=null,historyTicket=0,owner=null;
function resetPanels(){formState=null;editor.replaceChildren();editor.hidden=true;historyState=null;historyTicket++;history.replaceChildren();history.hidden=true;status('')}
function contextStock(id,c=ctx()){return c?.inventory.find(x=>x.recordId===id)||null}
function allowed(c){return !!c&&!c.busy&&!c.pending&&!c.invalidJournal&&!submitting}
function addAction(parent,caption,fn,c,style=''){const b=button(caption,fn,style);b.disabled=!allowed(c);parent.append(b);return b}
let renderedOwner=null;
function renderInventory(){
 const c=ctx();
 const expanded=new Set(c && c.owner===renderedOwner
  ? Array.from(root.querySelectorAll('details[open][data-disclosure]'),d=>d.dataset.disclosure) : []);
 renderedOwner=c?.owner??null;
 root.replaceChildren();
 if(!c){$('imc-total').textContent='—';$('imc-locations').textContent='—';add.disabled=true;receiveEntry.disabled=true;recover.hidden=true;return}
 refreshStorageFilter(c);const active=c.inventory.filter(x=>!isArchived(x));
 $('imc-total').textContent=String(active.reduce((n,x)=>n+Number(x.quantity||0),0));
 $('imc-locations').textContent=String(active.length);
 add.disabled=!allowed(c);receiveEntry.disabled=!allowed(c)||!active.length;recover.hidden=!(c.pending||c.invalidJournal);recover.disabled=c.busy||submitting||c.invalidJournal;
 if(c.invalidJournal)status('Respaldo de movimiento ilegible. No borres los datos del navegador; solicita revisión.','error');
 else if(c.pending&&!submitting)status('Hay un movimiento pendiente. Recupera el mismo identificador antes de registrar otro.','warn');
 const term=search.value.trim().toLocaleLowerCase('es');
 const shown=c.inventory.filter(x=>(archived.checked||!isArchived(x))&&storageMatches(x)&&matchesCategory(x,filter.value)&&[labelOf(x),categoryPath(categoryRows.find(y=>y.id===x.categoryId))].join(' ').toLocaleLowerCase('es').includes(term));
 if(!shown.length){root.append(el('p',term?'No hay resultados para esta búsqueda.':'No hay ubicaciones registradas para mostrar.','imc-muted'));return}
 for(const x of shown){
  const card=el('article',null,'imc-card'),top=el('div',null,'imc-card-top'),left=el('div'),right=el('div',null,'imc-qty');
  left.append(el('h3',x.part||'SP sin identificar'),el('p',[x.location,x.locker||x.locationDetail&&'Gaveta '+x.locationDetail].filter(Boolean).join(' · '),'imc-muted'));
  right.append(el('strong',String(x.quantity??'—')),el('small',isArchived(x)?'Archivado':'Disponibles'));
  if(x.category||x.description)left.append(el('p',[categoryPath(categoryRows.find(y=>y.id===x.categoryId))||x.category,x.description].filter(Boolean).join(' · '),'imc-muted'));top.append(left,right);card.append(top);
  const actions=el('div',null,'imc-actions');
  if(isArchived(x))addAction(actions,'Reactivar',()=>openForm('reactivate',x),c);
  else addAction(actions,'＋ Recibir piezas',()=>openForm('receive',x),c,'imc-primary');
  const hist=button('Movimientos',()=>openHistory(x.recordId,x.part));hist.disabled=submitting;actions.append(hist);card.append(actions);
  if(!isArchived(x)){
   const d=el('details'),s=el('summary','Más opciones');d.dataset.disclosure='actions:'+x.recordId;d.open=expanded.has(d.dataset.disclosure);d.append(s);
   const sub=el('div',null,'imc-actions imc-more');
   addAction(sub,'Retirar piezas',()=>openForm('withdraw',x),c);
   addAction(sub,'Transferir',()=>openForm('transfer',x),c);
   addAction(sub,'Ajustar conteo',()=>openForm('adjust',x),c);
   addAction(sub,'Corregir datos',()=>openForm('edit',x),c);
   const a=addAction(sub,'Archivar ubicación',()=>openForm('archive',x),c);a.disabled=a.disabled||Number(x.quantity)!==0;
   window.__itechModuleUI?.cleanupControl?.(sub,'inventory',x,$('imc-info'));
   d.append(sub);
   if(Number(x.quantity)!==0)d.append(el('p','Para archivar, la ubicación debe tener saldo cero.','imc-muted'));
   card.append(d);
  }
  const legacy=(Array.isArray(x.history)?x.history:[]).filter(y=>!y.operationId);
  if(legacy.length){
   const d=el('details'),s=el('summary','Historial anterior ('+legacy.length+')');d.dataset.disclosure='history:'+x.recordId;d.open=expanded.has(d.dataset.disclosure);d.append(s);
   for(const y of [...legacy].reverse())d.append(el('p',[y.changedAt&&new Date(y.changedAt).toLocaleString('es-PR'),y.reason,y.previous?.quantity!=null?'Saldo anterior: '+y.previous.quantity:''].filter(Boolean).join(' · '),'imc-muted'));
   card.append(d);
  }
  root.append(card);
 }
}
function setFormDisabled(value){if(!formState)return;for(const b of formState.form.querySelectorAll('button,input,select,textarea'))b.disabled=value;if(!value)formState.toggleLocation?.()}
function closeForm(){formState=null;editor.hidden=true;editor.replaceChildren()}
async function openForm(action,stock=null,original=null){
 if(action==='new'||action==='edit'){try{[categoryRows,storageRows]=await Promise.all([window.__itechCategoryAPI.list(),window.__itechStorageAPI.list()])}catch(e){status('Catálogo no disponible: '+e.message,'error');return}}
 const c=ctx();if(!allowed(c)){status('Espera la sincronización o recupera el movimiento pendiente.','warn');return}
 editor.replaceChildren();editor.hidden=false;
 const title=el('h3',kinds[action]||'Movimiento');editor.append(title);
 if(stock)editor.append(el('p',labelOf(stock),'imc-muted'));
 if(action==='reverse')editor.append(el('p','Se registrará una operación compensatoria. No se eliminará el movimiento original.'+(original.kind==='replacement'?' Confirma la devolución física; el historial de instalación se conserva.':''),'imc-warning'));
 if(action==='withdraw')editor.append(el('p','Retiro independiente. Si estás registrando un reemplazo, usa Reemplazos y Mantenimiento para descontar una sola vez.','imc-warning'));
 if(action==='edit')editor.append(el('p','Solo para corregir un dato escrito incorrectamente. Para mover piezas físicamente, usa Transferir.','imc-warning'));
 const form=el('form'),summary=el('div',null,'imc-preview');let category=null,description=null,qty=null,location=null,locker=null,drawer=null,destination=null,part=null,reason=null,ref=null,toggleLocation=null;
 const needsQty=['receive','withdraw','transfer','adjust','new'].includes(action);
 if(action==='new'||action==='edit'){
  part=field('part',window.itechRecordFields.label('part'),'text',stock?.part||'',true,{maxlength:80});form.append(part.wrap);category=selectField('categoryId','Categoría de pieza',[['','Sin asignar / conservar categoría anterior'],...categoryRows.filter(x=>!x.archived||x.id===stock?.categoryId).map(x=>[x.id,(categoryRows.find(p=>p.id===x.parent_id)?.name?categoryRows.find(p=>p.id===x.parent_id).name+' / ':'')+x.name])],stock?.categoryId||'',false);description=field('description','Descripción de la pieza','text',stock?.description||'',false,{maxlength:200});form.append(category.wrap,description.wrap);
  location=field('location','Ubicación del SP (existente o nueva)','text',stock?.location||'',true,{maxlength:120,list:'imc-location-options'});const dl=el('datalist');dl.id='imc-location-options';for(const v of new Set(['Storage · Módulo 1','Storage · Módulo 2','Piso de producción · Locker',...c.inventory.map(x=>x.location).filter(Boolean)])){const o=el('option');o.value=v;dl.append(o)}location.wrap.append(dl);
  locker=selectField('locker','Locker',[['','Seleccionar locker'],['Labelling','Labelling'],['PKG Single Swab','PKG Single Swab']],stock?.locker||'');
  drawer=field('drawer','Número de gaveta','text',stock?.locationDetail||'',true,{maxlength:40});
  form.append(location.wrap,locker.wrap,drawer.wrap);
  const physical=selectField('storageLocationId','Ubicación física verificada',[['','Sin asociación física'],...storageRows.filter(r=>r.status==='active'||r.id===stock?.storageLocationId).map(r=>[r.id,r.code+' · '+r.area])],stock?.storageLocationId||'',false);
  form.append(physical.wrap);physical.i.onchange=()=>{const r=storageRows.find(x=>x.id===physical.i.value);if(r){location.i.value='Storage · Módulo '+r.module;drawer.i.value=String(r.slot);toggleLocation()}};
  form.dataset.storageSelector='true';
  toggleLocation=()=>{const useLocker=location.i.value==='Piso de producción · Locker';locker.wrap.hidden=!useLocker;locker.i.disabled=!useLocker;locker.i.required=useLocker;drawer.wrap.hidden=useLocker;drawer.i.disabled=useLocker;drawer.i.required=!useLocker&&['Storage · Módulo 1','Storage · Módulo 2'].includes(location.i.value)};
  location.i.oninput=toggleLocation;location.i.onchange=toggleLocation;toggleLocation();
 }
 if(action==='transfer'){
  const matches=c.inventory.filter(y=>y.recordId!==stock.recordId&&!isArchived(y)&&String(y.part).trim().toUpperCase()===String(stock.part).trim().toUpperCase());
  destination=selectField('destinationId','Ubicación de destino',[['','Seleccionar destino'],...matches.map(y=>[y.recordId,labelOf(y)+' · '+y.quantity+' disponibles'])]);
  form.append(destination.wrap);
  if(!matches.length)form.append(el('p','Registra primero otra ubicación del mismo SP.','imc-warning'));
 }
 if(needsQty){
  qty=field('quantity',action==='adjust'?'Cantidad contada físicamente':action==='new'?'Existencia inicial':'Cantidad de piezas','number',action==='adjust'?stock.quantity:action==='new'?'0':'1',true,{min:['new','adjust'].includes(action)?0:1,max:2147483647,step:1,inputmode:'numeric'});
  form.append(qty.wrap);
 }
 if(action==='receive'){reason=selectField('reason','Motivo',[['Compra recibida','Compra recibida'],['Devolución al almacén','Devolución al almacén'],['Otra entrada autorizada','Otra entrada autorizada']],'Compra recibida');}
 else reason=field('reason','Motivo / justificación','text',action==='new'?'Registro de nueva ubicación':action==='reactivate'?'Reactivación de ubicación':'',true,{maxlength:300});
 form.append(reason.wrap);
 ref=field('reference','Referencia (PO, recibo o documento)','text','',action==='receive'||action==='reverse'&&original?.kind==='replacement',{maxlength:150});form.append(ref.wrap);
 if(action==='receive')reason.i.onchange=()=>{ref.i.required=reason.i.value==='Compra recibida';};
 const refreshPreview=()=>{
  summary.replaceChildren();if(!qty)return;
  const q=Number(qty.i.value),valid=qty.i.value!==''&&Number.isSafeInteger(q)&&q>=Number(qty.i.min)&&q<=2147483647;
  if(!valid){summary.textContent='Introduce una cantidad entera válida.';return}
  const before=Number(stock?.quantity||0),after=action==='adjust'||action==='new'?q:before+(['withdraw','transfer'].includes(action)?-q:q);
  for(const [title,num] of [['Actual',before],['Movimiento',action==='adjust'?q-before:action==='new'?q:['withdraw','transfer'].includes(action)?-q:q],['Resultado estimado',after]]){const v=el('div');v.append(el('small',title),el('strong',String(num)));summary.append(v)}
  if(after<0)summary.append(el('p','Existencia insuficiente.','imc-warning'));
 };
 if(qty){form.append(summary);qty.i.oninput=refreshPreview;refreshPreview();form.append(el('p','El servidor confirmará el saldo definitivo al registrar el movimiento.','imc-muted'));}
 const actions=el('div',null,'imc-actions'),submit=el('button',action==='receive'?'Confirmar recepción':'Confirmar movimiento','imc-primary');submit.type='submit';
 actions.append(submit,button('Cancelar',closeForm));form.append(actions);editor.append(form);
 formState={form,toggleLocation};
 form.onsubmit=async e=>{
  e.preventDefault();if(submitting)return;
  const latest=ctx();if(!allowed(latest)){status('Espera o recupera el movimiento pendiente.','warn');return}
  const request={action,reason:reason.i.value.trim(),reference:ref.i.value.trim()};
  if(stock)request.recordId=stock.recordId;
  if(qty)request.quantity=qty.i.value;
  if(destination)request.destinationId=destination.i.value;
  if(part){request.part=part.i.value.trim();if(category.i.value&&category.i.value!==stock?.categoryId)request.categoryId=category.i.value;else if(!category.i.value&&stock?.categoryId)request.categoryId=null;const physical=form.elements.storageLocationId;if(physical&&physical.value!==(stock?.storageLocationId||''))request.storageLocationId=physical.value||null;request.description=description.i.value.trim();request.location=location.i.value.trim();request.locker=locker.i.disabled?'':locker.i.value;request.drawer=drawer.i.disabled?'':drawer.i.value.trim()}
  if(action==='adjust')request.expected=String(stock.quantity);
  if(action==='edit')request.expectedUpdatedAt=stock.updatedAt||stock.date||null;
  if(action==='reverse')request.reverseOf=original.operation_id;
  if(!request.reason){status('Indica el motivo.','error');return}
  submitting=true;setFormDisabled(true);renderInventory();status('Enviando movimiento…','warn');
  try{
   const outcome=await api().apply(request);const r=outcome.result;
   closeForm();status('Movimiento confirmado · R'+r.revision+' · '+r.balances.map(x=>x.part+': '+x.before+' '+(x.delta>=0?'+':'')+x.delta+' = '+x.after).join(' | ')+(outcome.refreshed?'':' · Recarga la vista para ver el saldo.'),'ok');
   if(historyState)await openHistory(historyState.stockId,historyState.title);
  }catch(err){status(err.message,'error')}
  finally{submitting=false;setFormDisabled(false);renderInventory()}
 };
 editor.scrollIntoView({behavior:'smooth',block:'nearest'});form.querySelector('input,select')?.focus({preventScroll:true});
}
async function recoverMovement(){
 if(submitting)return;submitting=true;renderInventory();status('Reconciliando el movimiento con el servidor…','warn');
 try{const x=await api().apply();closeForm();status('Operación confirmada, sin duplicar · R'+(x.result.revision??ctx()?.revision??'—')+(x.refreshed?'':' · Recarga la vista.'),'ok')}
 catch(e){status(e.message,'error')}finally{submitting=false;renderInventory()}
}
function drawHistory(){
 if(!historyState)return;const hs=historyState,c=ctx();history.replaceChildren();history.hidden=false;
 const head=el('div',null,'imc-history-head');head.append(el('h3',hs.title?'Movimientos · '+hs.title:'Historial de movimientos'),button('Cerrar',()=>{historyTicket++;historyState=null;history.hidden=true;history.replaceChildren()}));history.append(head);
 if(hs.loading)history.append(el('p','Consultando historial confirmado…','imc-muted'));
 if(hs.error)history.append(el('p',hs.error,'imc-warning'));
 for(const m of hs.rows){
  const row=el('article',null,'imc-movement'),top=el('div',null,'imc-card-top'),a=el('div'),n=el('strong',(m.delta>0?'+':'')+m.delta,m.delta>0?'imc-positive':m.delta<0?'imc-negative':'');
  a.append(el('strong',kinds[m.kind]||m.kind),el('p',[m.part,m.location,m.locker||m.drawer&&'Gaveta '+m.drawer].filter(Boolean).join(' · '),'imc-muted'));top.append(a,n);
  row.append(top,el('p',m.before_qty+' → '+m.after_qty+' disponibles · R'+m.revision),el('p',new Date(m.occurred_at).toLocaleString('es-PR',{timeZone:'America/Puerto_Rico'})+' · '+m.actor_name,'imc-muted'),el('p',m.reason+(m.reference?' · Ref. '+m.reference:''),'imc-muted'));
  const details=el('details');details.append(el('summary','Trazabilidad'),el('p','ID: '+m.operation_id+(m.reverse_of?' · Reversión de '+m.reverse_of:''),'imc-muted'));row.append(details);
  if(m.reversed)row.append(el('p','Movimiento revertido','imc-muted'));
  else if(['receive','withdraw','transfer','adjust','new'].includes(m.kind)&&m.delta!==0){const b=button('Registrar reversión',()=>openForm('reverse',contextStock(m.stock_id),m));b.disabled=!allowed(c);row.append(b)}
  if(m.kind==='replacement'&&!m.reversed)row.append(el('p','Consulta la anulación y el estado en Reemplazos y Mantenimiento.','imc-muted'));
  history.append(row);
 }
 if(!hs.loading&&!hs.error&&!hs.rows.length)history.append(el('p','No hay movimientos en esta consulta.'));
 if(hs.next!=null&&!hs.loading)history.append(button('Cargar más',()=>loadHistory(false)));
}
async function loadHistory(reset){
 const hs=historyState;if(!hs||hs.loading)return;
 hs.loading=true;hs.error='';const ticket=++historyTicket;drawHistory();
 try{const r=await api().history({before:reset?null:hs.next,limit:50,maxRevision:hs.revision,stockId:hs.stockId});if(ticket!==historyTicket||historyState!==hs)return;hs.rows=reset?r.rows:[...hs.rows,...r.rows];hs.next=r.next}
 catch(e){if(ticket!==historyTicket||historyState!==hs)return;hs.error=e.message}
 finally{if(ticket===historyTicket&&historyState===hs){hs.loading=false;drawHistory()}}
}
async function openHistory(stockId=null,title=''){
 const c=ctx();if(!c)return;historyState={stockId,title,revision:c.revision,rows:[],next:null,loading:false,error:''};await loadHistory(true);history.scrollIntoView({behavior:'smooth',block:'nearest'});
}
function openReceiptPicker(){const c=ctx();if(!allowed(c))return;const rows=c.inventory.filter(x=>!isArchived(x));if(!rows.length){status('Registra primero una pieza.','warn');return}editor.replaceChildren();editor.hidden=false;const heading=el('h3','Recibir mercancía');const label=el('label','Selecciona la pieza y ubicación');const select=el('select');select.setAttribute('aria-label','Pieza y ubicación de recepción');for(const x of rows)select.add(new Option(labelOf(x),x.recordId));label.append(select);const next=button('Continuar a recepción',()=>{const stock=ctx()?.inventory.find(x=>x.recordId===select.value&&!isArchived(x));if(stock)openForm('receive',stock);else status('La ubicación ya no está disponible.','warn')},'imc-primary');const cancel=button('Cancelar',()=>{editor.replaceChildren();editor.hidden=true});editor.append(heading,label,next,cancel);editor.scrollIntoView({behavior:'smooth',block:'nearest'});select.focus()}
search.oninput=()=>{if(/^\s*(?:sp[-\s]*)?\d+/i.test(search.value)){storageFilter.value='';filter.value=''}renderInventory()};archived.onchange=renderInventory;add.onclick=()=>openForm('new');recover.onclick=recoverMovement;$('imc-all-history').onclick=()=>openHistory();
window.__itechInventoryRefresh=()=>{renderInventory();if(historyState&&!historyState.loading)drawHistory()};
window.__itechInventorySession=()=>{categoryRows=[];filter.replaceChildren(new Option('Todas las categorías',''));refreshCategories();const c=ctx();if(owner!==c?.owner){owner=c?.owner||null;resetPanels()}renderInventory()};
const originalRender=render;render=function(){originalRender();renderInventory()};
renderInventory();
})();