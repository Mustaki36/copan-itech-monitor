/* COPAN i-TECH MONITOR v0.02.4-dev | unified shared workspace */
(function(){
'use strict';
const PROJECT_URL='https://ibfumrtndydhosceiakx.supabase.co',KEY='sb_publishable_Vf8gNc33xN6010FIPg-z2g_e_AdJAEp';
const FIELDS=['printer','inspection','inventory','replacement'];
const $=id=>document.getElementById(id);
const clone=x=>JSON.parse(JSON.stringify(x));
const valid=x=>x&&FIELDS.every(k=>Array.isArray(x[k]));
let api=null,member=null,rev=null,queue=Promise.resolve(),pending=0,frozen=false,loading=false,source=null,recovery=false,epoch=0;
const activeJournal=new Set();
let realtimeChannel=null,realtimeReady=false,refreshRequested=false,movementBusy=false;
const movementPrefix=owner=>'itech-movement-pending-v053:'+owner+':';
const movementKey=(owner,id)=>movementPrefix(owner)+id;
function movementJournal(owner){const prefix=movementPrefix(owner),items=[];for(let i=0;i<localStorage.length;i++){const key=localStorage.key(i);if(!key||!key.startsWith(prefix))continue;const raw=localStorage.getItem(key);if(raw===null)continue;const item=JSON.parse(raw);if(!item||typeof item.operationId!=='string'||key!==movementKey(owner,item.operationId)||!item.request||typeof item.request!=='object')throw Error('Respaldo de movimiento ilegible; requiere recuperación');items.push(item)}return items.sort((a,b)=>String(a.at).localeCompare(String(b.at)))[0]||null}
function hasMovementJournal(){if(!member)return false;try{return !!movementJournal(member.user_id)}catch{return true}}
const ensureIds=x=>{for(const k of FIELDS){const seen=new Set();for(const item of x[k]){if(!item||typeof item!=='object'||Array.isArray(item))throw Error('Registro inválido');if(!item.recordId)item.recordId=crypto.randomUUID();if(seen.has(item.recordId))throw Error('Identificador de registro duplicado');seen.add(item.recordId)}}return x};
const style=document.createElement('style');
style.textContent='.itech-locked main>:not(#itech-auth){display:none!important}#itech-auth[hidden],#itech-import[hidden],#itech-actions[hidden]{display:none!important}#itech-auth input{width:100%;background:#fff;color:#15273c;border-radius:8px;padding:14px;margin:7px 0 15px}#itech-auth label{display:block}#itech-auth button,#itech-actions button{min-height:44px;margin:7px}#itech-auth summary{cursor:pointer;color:#9dd2ff;padding:12px;font-weight:bold}#itech-auth{max-width:800px;margin:15px auto}#itech-status{font-size:14px;color:#9ee4ae;line-height:1.5}#itech-status.error{color:#ffb1b1}#itech-status.wait{color:#ffe0a0}#itech-import{border:1px solid #5b80a5;padding:15px;border-radius:10px}.itech-frozen #nav{opacity:.5;pointer-events:none}@media print{#itech-auth,#itech-status,#itech-actions,#itech-import,#itech-logout{display:none!important}}';
document.head.append(style);
const auth=document.createElement('section');auth.id='itech-auth';
auth.innerHTML='<h2>Iniciar sesión · COPAN i-TECH MONITOR</h2><p>Acceso a la aplicación completa con inventario compartido.</p><p id="itech-login-status" role="status">Conectando…</p><form id="itech-login"><label>Correo electrónico<input name="email" type="email" autocomplete="username" required></label><label>Contraseña<input name="password" type="password" autocomplete="current-password" required></label><button>Iniciar sesión</button><button type="button" id="itech-forgot">Recuperar contraseña</button></form><form id="itech-reset" hidden><label>Nueva contraseña<input name="password" type="password" minlength="12" required autocomplete="new-password"></label><label>Confirmar contraseña<input name="confirm" type="password" minlength="12" required autocomplete="new-password"></label><button>Guardar nueva contraseña</button></form><details id="itech-register"><summary>Crear cuenta nueva</summary><form id="itech-signup"><label>Nombre completo<input name="name" required></label><label>Correo<input name="email" type="email" required></label><label>Contraseña (mínimo 12 caracteres)<input name="password" type="password" minlength="12" required></label><label>Confirmar contraseña<input name="confirm" type="password" minlength="12" required></label><button>Crear cuenta</button></form><p>La cuenta requiere aprobación del administrador.</p></details><p>Tu inventario local no se borra ni se importa automáticamente.</p>';
document.querySelector('main').prepend(auth);
document.body.classList.add('itech-locked');
const syncBtn=$('sync-open'),syncParent=$('shared-detail-panel');
const oldNotice=$('shared-notice');
const status=document.createElement('p');status.id='itech-status';status.setAttribute('role','status');status.textContent='Sin sesión';syncParent.append(status);
const buttons=document.createElement('div');buttons.id='itech-actions';buttons.hidden=true;buttons.innerHTML='<button id="itech-download" type="button">Descargar cambios pendientes</button><button id="itech-reload" type="button">Recargar desde servidor</button>';syncParent.append(buttons);
const importBox=document.createElement('section');importBox.id='itech-import';importBox.hidden=true;auth.after(importBox);
// Compact connection state; critical sync alerts remain visible outside the collapsed panel.
function compactState({authorized,revision,pending,frozen,realtime,online,mode,warning}){
 const suffix=revision===null?'':' · R'+revision;
 if(frozen||mode==='error'||online===false)return {state:'error',label:!authorized?'Acceso / conexión pendiente':online===false?'Sin conexión'+suffix:'Revisar sincronización'+suffix};
 if(!authorized)return {state:'neutral',label:'Sin sesión · Inventario compartido'};
 if(pending)return {state:'wait',label:'Guardando cambios'+suffix};
 if(warning)return {state:'wait',label:'Revisar respaldos'+suffix};
 return {state:'online',label:'Conectado'+suffix+' · '+(realtime?'Realtime':'Consulta periódica')};
}
function report(message,mode){
 let notes=[],warnings=[];
 if(member){
  try{
   const n=journalEntries(member.user_id).filter(x=>!activeJournal.has(x.key)).length;
   const savedMovement=movementJournal(member.user_id);
   if(!movementBusy&&savedMovement)warnings.push(['catalog','printer_archive'].includes(savedMovement.request.action)
     ? 'Cambio de equipo sin confirmar. Abre Gestión de RIS y PR y recupera la operación.'
     : 'Movimiento de inventario sin confirmar. Abre Inventario y usa Recuperar movimiento; no lo registres otra vez.');
   if(n)warnings.push(n+' respaldo(s) de cambios pendientes conservados. Descárgalos y reconcilia antes de repetir cambios.');
   if(localStorage.getItem('itech-shared-pending-v1')!==null)warnings.push('Respaldo de versión anterior sin identidad: conservado; requiere revisión autorizada.');
   buttons.hidden=!(frozen||n);
   $('itech-download').disabled=!n;
  }catch{warnings.push('No se pudo consultar el almacenamiento local. No borres los datos del navegador.')}
 }else buttons.hidden=true;
 if(member&&!frozen)notes.push(realtimeReady?'Realtime conectado.':'Consulta periódica de respaldo.');
 notes.push(...warnings);
 status.textContent=[message,...notes].join(' ');status.className=mode||'';
 const compact=compactState({authorized:!!member,revision:rev,pending,frozen:frozen&&!!member,realtime:realtimeReady,online:navigator.onLine,mode,warning:warnings.length>0});
 const label=$('shared-summary'),overview=$('shared-overview'),alert=$('shared-alert');
 if(label.textContent!==compact.label)label.textContent=compact.label;
 overview.dataset.state=compact.state;
 const attention=[...(mode==='error'||(member&&frozen)?[message]:[]),...warnings].filter(Boolean).join(' ');
 const notice=attention?'Revisa Detalles: '+attention:'';
 if(alert.textContent!==notice)alert.textContent=notice;
 alert.hidden=!notice;
 syncBtn.textContent=member?'Inventario':'Iniciar sesión';
 oldNotice.textContent=member?'Supabase · Acceso autorizado · '+(member.display_name||'Usuario autorizado'):'Supabase · Acceso con cuenta autorizada';
 const logout=$('itech-logout');if(logout)logout.hidden=!member;
}
window.__itechCanReload=()=>!member||(!pending&&!frozen&&!movementBusy&&!hasMovementJournal());
function info(message){$('itech-login-status').textContent=message}
function exportFile(x,filename){const u=URL.createObjectURL(new Blob([JSON.stringify(x,null,2)],{type:'application/json'}));const a=document.createElement('a');a.href=u;a.download=filename;a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)}
const local=()=>{try{const x=JSON.parse(localStorage.getItem('itech-monitor-v1')||'null');return valid(x)?x:null}catch{return null}};
// A distinct journal per operation prevents a new save or browser tab from
// overwriting a previously unconfirmed edit. The legacy backup is never changed.
function pendingPrefix(owner){return 'itech-pending-v2:'+owner+':'}
function journalEntries(owner){
 const prefix=pendingPrefix(owner),out=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(!key||!key.startsWith(prefix))continue;
  const raw=localStorage.getItem(key);
  if(raw===null)continue;
  try{out.push({key,entry:JSON.parse(raw)})}catch{out.push({key,entry:{unparsed:raw}})}
 }
 return out;
}
function savePending(x,owner){
 const key=pendingPrefix(owner)+crypto.randomUUID();
 const value=JSON.stringify({at:new Date().toISOString(),owner,baseRevision:rev,dataset:x});
 if(localStorage.getItem(key)!==null)throw Error('Identificador de respaldo duplicado');
 localStorage.setItem(key,value);
 if(localStorage.getItem(key)!==value)throw Error('No se pudo verificar el respaldo local');
 return key;
}
function syncSave(x){
 const owner=member.user_id,sessionEpoch=epoch;
 x=ensureIds(x);
 const key=savePending(x,owner);
 activeJournal.add(key);
 pending++;
 report('Guardando en Supabase…','wait');
 queue=queue.then(async()=>{
   if(epoch!==sessionEpoch||member?.user_id!==owner||frozen){activeJournal.delete(key);if(epoch===sessionEpoch&&member?.user_id===owner)report('Cambios pendientes conservados.','error');return}
   const expected=rev;
   const result=await api.from('itech_workspace').update({dataset:x,revision:expected+1,updated_at:new Date().toISOString(),updated_by:owner}).eq('id','main').eq('revision',expected).select('revision').maybeSingle();
   if(result.error)throw result.error;
   if(!result.data||Number(result.data.revision)!==expected+1)throw Error('Conflicto o confirmación incierta: se conserva tu respaldo. No repitas sin verificar.');
   // A confirmed response can clear only its own journal, never another operation.
   activeJournal.delete(key);
   try{localStorage.removeItem(key)}catch{/* leave the recoverable duplicate */}
   if(epoch!==sessionEpoch||member?.user_id!==owner)return;
   rev=Number(result.data.revision);source=clone(x);pending--;
   if(!pending){report('Sincronizado · revisión '+rev);requestRefresh();void window.__itechModuleUI?.refresh();void window.__itechCatalogUI?.refresh();}
 }).catch(e=>{
   activeJournal.delete(key);
   if(epoch!==sessionEpoch||member?.user_id!==owner)return;
   frozen=true;document.body.classList.add('itech-frozen');
   report('ERROR DE SINCRONIZACIÓN: '+e.message+'. Se conservaron los cambios sin confirmar.','error');
 });
}
window.__itechSave=function(){
 if(!member||rev===null||frozen||movementBusy||hasMovementJournal())throw Error('Sesión no disponible o movimiento pendiente de reconciliar');
 if(!valid(db))throw Error('Datos inválidos');
 ensureIds(db);syncSave(clone(db));
};
window.__itechReportContext=()=>member&&source&&rev!==null&&!pending&&!frozen&&!movementBusy&&!hasMovementJournal()?{dataset:clone(source),revision:rev,preparedBy:member.display_name||'Usuario autorizado',owner:member.user_id}:null;
// Stock transactions use a separate persistent operation journal and a stable UUID.
// A retry sends the same request and operation ID; the server returns the original outcome.
function inventoryContext(){
 if(!member||!source)return null;
 let recovery=null,invalid=false;try{recovery=movementJournal(member.user_id)}catch{invalid=true}
 return {owner:member.user_id,revision:rev,inventory:clone(source.inventory),busy:movementBusy||pending>0||frozen,pending:recovery,invalidJournal:invalid};
}
// Lifecycle operations share the same account-scoped retry journal as stock movements.
function moduleCall(request, id) {
 const {cycleId, serial, installedAt, endedAt} = request;
 switch (request.action) {
  case 'catalog': return ['itech_catalog_apply',{p_operation:id,p_expected:request.revision,p_request:request.change}];
  case 'retire_test': return ['itech_retire_test_record',{p_operation:id,p_kind:request.kind,p_id:request.recordId,p_reason:request.reason}];
  case 'module_link': return ['itech_module_link',{p_cycle:cycleId,p_serial:serial,p_installed_at:installedAt}];
  case 'printer_archive': return ['itech_printer_archive',{p_operation:id,p_printer:request.printerId,p_archived:request.archived,p_expected:request.revision}];
  case 'module_end': return ['itech_module_end',{p_cycle:cycleId,p_ended_at:endedAt}];
  case 'module_cancel': return ['itech_module_cancel',{p_id:cycleId,p_operation:id,p_kind:request.kind,p_reason:request.reason,p_reference:request.reference}];
  case 'module_replace': return ['itech_module_replace',{p_operation:id,p_request:request.movement,p_serial:serial,p_installed_at:installedAt,p_previous_cycle:request.previousCycle}];
  default: return null;
 }
}
function confirmedModuleResult(request, result, id) {
 if (!result) return false;
 if (request.action==='catalog') return result.operationId===id && result.action===request.change.action && Number.isSafeInteger(result.revision) && result.revision===request.revision+1;
 if (request.action==='retire_test') return result.operationId===id && result.recordId===request.recordId && result.kind===request.kind && Number.isSafeInteger(result.revision) && ['retired','archived_stock','documentary_cancellation'].includes(result.effect);
 if (request.action==='module_cancel') return result.replacementId===request.cycleId && typeof result.duplicate==='boolean';
 if (request.action==='printer_archive') return result.operationId===id && result.printerId===request.printerId && result.archived===request.archived && result.revision===request.revision+1;
 if (request.action==='module_replace') return result.operationId===id && !!result.replacementId && !!result.moduleId && Array.isArray(result.balances) && Number.isSafeInteger(Number(result.revision));
 return result.cycleId===request.cycleId && !!result.moduleId;
}
async function applyInventory(request=null,operationId=null){
 if(!member||!source||frozen||movementBusy||pending)throw Error('Espera la sincronización o recarga la revisión confirmada');
 if(navigator.onLine===false)throw Error('Sin conexión; no se envió ningún movimiento');
 const owner=member.user_id,sessionEpoch=epoch;
 const saved=movementJournal(owner);
 if(saved){
  if(request!==null&&operationId!==saved.operationId)throw Error('Recupera primero el movimiento pendiente');
  if(request!==null&&JSON.stringify(request)!==JSON.stringify(saved.request))throw Error('Los datos pendientes no coinciden');
  request=saved.request;operationId=saved.operationId;
 }else{
  if(!request||typeof request.action!=='string')throw Error('No hay movimiento pendiente');
  operationId=operationId||crypto.randomUUID();
  const key=movementKey(owner,operationId),raw=JSON.stringify({operationId,request,at:new Date().toISOString()});
  if(localStorage.getItem(key)!==null)throw Error('Operación ya registrada localmente');
  localStorage.setItem(key,raw);
  if(localStorage.getItem(key)!==raw)throw Error('No se pudo verificar el respaldo; no se envió el movimiento');
 }
 const key=movementKey(owner,operationId);
 movementBusy=true;pending++;report('Registrando operación…','wait');window.__itechInventoryRefresh?.();
 let confirmed=null,refreshFailed=false,uncertain=false;
 try{
  const lifecycle=moduleCall(request,operationId);
  const [name,args]=lifecycle||['itech_inventory_apply',{p_operation_id:operationId,p_request:request}];
  const res=await api.rpc(name,args);
  if(res.error){
   // Only a confirmed SQL-state rejection allows the pending journal to be released.
   // Network/transport/5xx errors remain uncertain and must be reconciled with the same UUID.
   const definitive=res.error.code==='40001'||
     (typeof res.error.code==='string'&&(/^[0-9A-Z]{5}$/.test(res.error.code)||res.error.code==='PGRST202')&&res.status>=400&&res.status<500);
   if(definitive){localStorage.removeItem(key);throw Error(res.error.message||'Movimiento rechazado por el servidor')}
   uncertain=true;throw Error('Resultado incierto. Usa Recuperar movimiento; no repitas la entrada.');
  }
  const result=res.data;
  if(lifecycle ? !confirmedModuleResult(request,result,operationId) : (!result||result.operationId!==operationId||!Number.isSafeInteger(Number(result.revision))||!Array.isArray(result.balances))){
   uncertain=true;throw Error('Confirmación incompleta. Recupera el movimiento usando el mismo identificador.');
  }
  confirmed=result;
  try{localStorage.removeItem(key)}catch{/* retry remains idempotent */}
  if(epoch!==sessionEpoch||member?.user_id!==owner)return {confirmed:true,refreshed:false,result};
  try{
   const latest=await fetchWorkspace();
   if(epoch!==sessionEpoch||member?.user_id!==owner)return {confirmed:true,refreshed:false,result};
   if(Number(latest.revision)<Number(result.revision??result.inventoryResult?.revision??0))throw Error('Revisión aún no disponible');
   rev=Number(latest.revision);source=clone(latest.dataset);db=clone(latest.dataset);render();
   if(lifecycle) await window.__itechModuleUI?.refresh();
  }catch{refreshFailed=true;frozen=true;document.body.classList.add('itech-frozen')}
  return {confirmed:true,refreshed:!refreshFailed,result};
 }catch(e){
  if(!confirmed&&localStorage.getItem(key)!==null)uncertain=true;
  if(uncertain)throw Error('Movimiento sin confirmación definitiva. Recupera el mismo movimiento; no lo dupliques. '+e.message);
  throw e;
 }finally{
  if(epoch===sessionEpoch&&member?.user_id===owner){
   movementBusy=false;pending=Math.max(0,pending-1);
   if(confirmed)report(refreshFailed?'Movimiento confirmado; recarga la revisión del servidor.':'Operación confirmada · revisión '+(confirmed.revision??rev),refreshFailed?'error':'');
   else report(uncertain?'Resultado del movimiento incierto; recupera desde Inventario.':'Movimiento no completado.',uncertain?'error':'wait');
   window.__itechInventoryRefresh?.();void window.__itechCatalogUI?.refresh();if(!frozen)requestRefresh();
  }
 }
}
async function inventoryHistory({before=null,limit=100,maxRevision=null,stockId=null}={}){
 if(!member)throw Error('Inicia sesión');
 const owner=member.user_id,sessionEpoch=epoch;
 const r=await api.rpc('itech_inventory_history',{p_before:before,p_limit:limit,p_max_revision:maxRevision,p_stock_id:stockId});
 if(epoch!==sessionEpoch||member?.user_id!==owner)throw Error('La sesión cambió');
 if(r.error)throw Error(r.error.message||'No se pudo consultar movimientos');
 if(!r.data||!Array.isArray(r.data.rows))throw Error('Historial no disponible');
 return r.data;
}
window.__itechInventoryAPI={context:inventoryContext,apply:applyInventory,history:inventoryHistory};
window.__itechModuleAPI={
 revision:()=>member?rev:null,
 async state(){
  if(!member||navigator.onLine===false)throw Error('Conecta la aplicación para consultar los módulos.');
  const current=epoch, res=await api.rpc('itech_module_state');
  if(current!==epoch)throw Error('La sesión cambió.');
  if(res.error)throw Error(res.error.message);
  if(!Array.isArray(res.data?.cycles)||typeof res.data.canManage!=='boolean'||!Number.isSafeInteger(res.data.revision))throw Error('El servidor devolvió un estado de módulos incompleto.');
  return res.data;
 },
 mutate(request){
  if(!moduleCall(request,null))throw Error('Operación de módulo desconocida.');
  return applyInventory(request);
 }
};
window.__itechPMReports={
 async execution(){
  if(!member||navigator.onLine===false)throw Error('Conéctate para consultar el historial de mantenimiento.');
  const sessionEpoch=epoch;
  const {data,error}=await api.rpc('itech_pm_execution_report');
  if(sessionEpoch!==epoch)throw Error('La sesión cambió.');
  if(error)throw Error(error.code==='42501'?'Se requiere acceso activo a mantenimiento preventivo.':error.message);
  if(!Number.isSafeInteger(data?.revision)||!Array.isArray(data.entries))throw Error('Historial de mantenimiento sin confirmar.');
  return data;
 }
};
window.__itechCatalogAPI={
 context:inventoryContext,
 async state(){
  if(!member||navigator.onLine===false)throw Error('Conéctate para consultar el catálogo.');
  const sessionEpoch=epoch;
  const response=await api.rpc('itech_catalog_state');
  if(sessionEpoch!==epoch)throw Error('La sesión cambió.');
  if(response.error)throw Error(response.error.message);
  const state=response.data;
  if(!state||!Number.isSafeInteger(state.revision)||typeof state.canManage!=='boolean'||typeof state.canAssign!=='boolean'||
    ![state.ris,state.prs,state.prTypes,state.printers,state.assignments].every(Array.isArray))throw Error('Catálogo incompleto. Actualiza antes de continuar.');
  return state;
 },
 mutate(change,revision){
  if(!Number.isSafeInteger(revision))throw Error('Actualiza la ficha antes de confirmar.');
  return applyInventory({action:'catalog',change,revision});
 },
 recover(){
  const item=inventoryContext()?.pending;
  if(!item||!['catalog','printer_archive'].includes(item.request.action))throw Error('No hay una operación de equipos pendiente.');
  return applyInventory(null,item.operationId);
 }
};
window.__itechPrinterArchive=(printerId,archived,revision=rev)=>applyInventory({action:'printer_archive',printerId,archived,revision});
window.__itechStorageAPI={
 async list(){if(!member)throw Error('Inicia sesión');const e=epoch;const r=await api.from('itech_storage_locations').select('*').order('module').order('slot');if(e!==epoch)throw Error('Sesión modificada');if(r.error)throw r.error;return r.data},
 async mutate(id,expected,data){if(!member||navigator.onLine===false)throw Error('Sesión o conexión no disponible');const e=epoch;const r=await api.rpc('itech_storage_mutate',{p_id:id,p_expected:expected,p_data:data});if(e!==epoch)throw Error('Sesión modificada');if(r.error)throw r.error;return r.data}
};
window.__itechCategoryAPI={
 async list(){if(!member)throw Error('Inicia sesión');const e=epoch;const r=await api.from('itech_categories').select('id,parent_id,name,description,icon,color,archived,updated_at').order('name');if(e!==epoch)throw Error('Sesión modificada');if(r.error)throw r.error;return r.data},
 async mutate(id,expected,action,data){if(!member||navigator.onLine===false)throw Error('Sesión o conexión no disponible');const e=epoch;const r=await api.rpc('itech_category_mutate',{p_id:id,p_expected:expected,p_action:action,p_data:data});if(e!==epoch)throw Error('Sesión modificada');if(r.error)throw r.error;return r.data}
};

async function fetchWorkspace(){
 const r=await api.from('itech_workspace').select('dataset,revision').eq('id','main').single();
 if(r.error)throw r.error;
 if(!valid(r.data.dataset))throw Error('Formato del servidor inválido');
 return r.data;
}
function showImport(){
 const d=local(),count=d?FIELDS.reduce((n,k)=>n+d[k].length,0):0;
 importBox.replaceChildren();
 importBox.hidden=!(count&&rev===0&&FIELDS.every(k=>source[k].length===0));
 if(importBox.hidden)return;
 const h=document.createElement('h3');h.textContent='Migración de registros locales';
 const p=document.createElement('p');p.textContent='Encontré '+count+' registros guardados en este dispositivo. Verifica que sean registros reales antes de enviarlos al inventario compartido.';
 const preview=document.createElement('details');const summary=document.createElement('summary');summary.textContent='Revisar registros antes de importar';preview.append(summary);for(const k of FIELDS){const title=document.createElement('h4');title.textContent=window.itechRecordFields.sections[k]+' ('+d[k].length+')';preview.append(title);for(const item of d[k]){const p=document.createElement('p');p.textContent=formatRecord(item);preview.append(p)}}const b=document.createElement('button');b.textContent='Importar '+count+' registros';
 b.onclick=()=>{if(pending||frozen)return;if(!confirm('¿Estos '+count+' registros son reales y autorizas migrarlos al inventario compartido?'))return;try{const candidate=ensureIds(clone(d));syncSave(clone(candidate));db=candidate;render();importBox.hidden=true}catch(e){report('Migración no enviada: '+e.message,'error')}};
 const e=document.createElement('button');e.textContent='Descargar copia local';e.onclick=()=>exportFile(d,'ITM-RESPALDO-LOCAL.json');
 importBox.append(h,p,preview,b,e);
}
async function pull(force){
 if(!member||loading||(!force&&(pending||frozen)))return false;
 const sessionEpoch=epoch,owner=member.user_id;
 loading=true;
 try{
  const r=await fetchWorkspace();
  if(epoch!==sessionEpoch||member?.user_id!==owner||(!force&&(pending||frozen)))return false;
  if(!force&&rev!==null&&Number(r.revision)<rev)return false;
  if(force||rev!==Number(r.revision)){rev=Number(r.revision);source=clone(r.dataset);db=clone(r.dataset);render();showImport();void window.__itechModuleUI?.refresh();void window.__itechCatalogUI?.refresh()}
  if(!frozen)report('Conectado · revisión '+rev+' · última consulta '+new Date().toLocaleTimeString('es-PR')+'.');
  return true;
 }finally{loading=false;if(refreshRequested&&!pending&&!frozen)requestRefresh()}
}
function requestRefresh(){
 if(!member||frozen)return;
 refreshRequested=true;
 if(loading||pending)return;
 refreshRequested=false;
 pull(false).catch(e=>report('Error consultando servidor: '+e.message,'error'));
}
function stopRealtime(){
 const channel=realtimeChannel;realtimeChannel=null;realtimeReady=false;refreshRequested=false;
 if(channel&&api)Promise.resolve(api.removeChannel(channel)).catch(()=>{});
}
function startRealtime(){
 stopRealtime();const sessionEpoch=epoch;
 const channel=api.channel('itech-workspace-'+crypto.randomUUID());realtimeChannel=channel;
 channel.on('postgres_changes',{event:'UPDATE',schema:'public',table:'itech_workspace',filter:'id=eq.main'},event=>{
  if(realtimeChannel!==channel||epoch!==sessionEpoch||!member)return;
  if(Number(event.new?.revision)>rev)requestRefresh();
 }).subscribe(state=>{
  if(realtimeChannel!==channel||epoch!==sessionEpoch||!member)return;
  realtimeReady=state==='SUBSCRIBED';
  if(!pending&&!frozen)report(realtimeReady?'Conexión Realtime establecida · revisión '+rev:'Realtime no confirmado; consulta periódica activa.',realtimeReady?'':'wait');
  if(realtimeReady)requestRefresh();
 });
}
async function authorize(session){
 if(!session||!session.user)throw Error('La sesión no está disponible');
 const authEpoch=epoch;
 const m=await api.from('itech_members').select('user_id,display_name,role,active').eq('user_id',session.user.id).eq('active',true).maybeSingle();
 if(m.error)throw m.error;
 if(!m.data)throw Error('Cuenta pendiente de autorización del administrador.');
 const r=await fetchWorkspace();
 if(epoch!==authEpoch)throw Error('La sesión cambió durante la autorización');
 stopRealtime();member=m.data;epoch++;pending=0;movementBusy=false;queue=Promise.resolve();
 rev=Number(r.revision);source=clone(r.dataset);db=clone(r.dataset);
 render();document.body.classList.remove('itech-locked','itech-frozen');auth.hidden=true;frozen=false;buttons.hidden=true;
 report('Conectado: '+member.display_name+' · revisión '+rev);
 window.__itechClearReport?.();window.__itechAcademyAccount?.(member.user_id);window.__itechInventorySession?.();window.__itechModuleUI?.session();window.__itechCatalogUI?.session();
 showImport();try{startRealtime()}catch(e){report('Realtime no disponible; consulta periódica activa.','wait')}
 if(!$('itech-logout')){
  const b=document.createElement('button');b.id='itech-logout';b.type='button';b.textContent='Cerrar sesión';
  b.onclick=async()=>{if(pending&&!frozen)return report('Hay operaciones pendientes; verifica la sincronización antes de salir.','wait');if(frozen&&!confirm('Los cambios no confirmados quedan en el respaldo de esta cuenta. ¿Cerrar sesión?'))return;await api.auth.signOut();location.reload()};
  syncParent.append(b);
 }
}
syncBtn.onclick=()=>{
 if(!member)return auth.scrollIntoView({behavior:'smooth'});
 const panel=$('p-inventory');
 if(panel.hidden)document.querySelector('button[aria-controls="p-inventory"]')?.click();
 else panel.scrollIntoView({behavior:'smooth'});
};
$('itech-download').onclick=()=>{
 if(!member)return;
 try{
  const entries=journalEntries(member.user_id).filter(x=>!activeJournal.has(x.key));
  if(!entries.length)return report('No hay respaldos pendientes de esta cuenta.');
  exportFile({kind:'itech-pending-v2',exportedAt:new Date().toISOString(),entries},'ITM-CAMBIOS-PENDIENTES.json');
  report('Respaldo preparado para descarga; los originales siguen en este navegador.','wait');
 }catch(e){report('No se pudo exportar: '+e.message,'error')}
};
$('itech-reload').onclick=async()=>{
 if(!confirm('Los cambios no sincronizados seguirán respaldados localmente. ¿Recargar desde el servidor?'))return;
 if(pending&&!frozen)return report('Hay operaciones en curso. Espera su confirmación.','wait');
 const sessionEpoch=epoch;
 try{
  await queue;
  if(epoch!==sessionEpoch||!member)return;
  if(!await pull(true))return report('Ya hay una consulta en curso. Vuelve a intentar.','wait');
  pending=0;frozen=false;document.body.classList.remove('itech-frozen');
  report('Última revisión del servidor cargada. Los respaldos pendientes permanecen intactos.','wait');
 }catch(e){report(e.message,'error')}
};
$('itech-login').onsubmit=async e=>{
 e.preventDefault();if(!api)return info('Supabase todavía no está disponible');
 const form=e.target;if(form.dataset.busy==='1')return;form.dataset.busy='1';const f=new FormData(form);info('Validando cuenta…');
 try{const a=await api.auth.signInWithPassword({email:String(f.get('email')).trim(),password:String(f.get('password'))});if(a.error)throw a.error;await authorize(a.data.session);e.target.reset()}
 catch(err){info(err.code==='invalid_credentials'?'Correo o contraseña incorrectos.':err.message)}finally{delete form.dataset.busy}
};
$('itech-forgot').onclick=async()=>{
 const e=$('itech-login').elements.email;if(!e.value||!e.checkValidity())return e.reportValidity();
 if(!api)return info('Sin conexión');
 try{const r=await api.auth.resetPasswordForEmail(e.value.trim(),{redirectTo:new URL('./index.html',location.href).href});if(r.error)throw r.error;info('Solicitud enviada. Si la cuenta existe, recibirás un correo de recuperación.')}catch(err){info(err.message)}
};
$('itech-reset').onsubmit=async e=>{
 e.preventDefault();if(!api||!recovery)return info('Abre un enlace de recuperación válido.');const f=e.target.elements;if(f.password.value!==f.confirm.value)return info('Las contraseñas no coinciden');
 try{const r=await api.auth.updateUser({password:f.password.value});if(r.error)throw r.error;recovery=false;e.target.hidden=true;$('itech-login').hidden=false;$('itech-register').hidden=false;history.replaceState(null,'',location.pathname);info('Contraseña actualizada. Puedes iniciar sesión.');await api.auth.signOut()}catch(err){info(err.message)}
};
$('itech-signup').onsubmit=async e=>{
 e.preventDefault();if(!api)return info('Supabase todavía no está disponible');const f=new FormData(e.target);if(f.get('password')!==f.get('confirm'))return info('Las contraseñas no coinciden');
 try{const r=await api.auth.signUp({email:String(f.get('email')).trim(),password:String(f.get('password')),options:{emailRedirectTo:new URL('./index.html',location.href).href,data:{display_name:String(f.get('name'))}}});if(r.error)throw r.error;if(r.data.session)await api.auth.signOut();e.target.reset();info('Registro procesado. Confirma el correo y solicita autorización al administrador.')}catch(err){info(err.message)}
};
setInterval(()=>requestRefresh(),9000);
document.addEventListener('visibilitychange',()=>{if(!document.hidden)requestRefresh()});
window.addEventListener('online',()=>requestRefresh());
window.addEventListener('offline',()=>{realtimeReady=false;if(member)report('Sin conexión. Los cambios sin confirmar se conservan localmente.','wait')});
(async()=>{
 try{
 const lib=await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.49.4/+esm');
 api=lib.createClient(PROJECT_URL,KEY,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 api.auth.onAuthStateChange((ev,s)=>{
  if(ev==='PASSWORD_RECOVERY'&&s){stopRealtime();epoch++;member=null;rev=null;pending=0;movementBusy=false;source=null;window.__itechInventorySession?.();window.__itechModuleUI?.session();window.__itechCatalogUI?.session();window.__itechClearReport?.();window.__itechAcademyAccount?.(null);recovery=true;document.body.classList.add('itech-locked');auth.hidden=false;$('itech-login').hidden=true;$('itech-register').hidden=true;$('itech-reset').hidden=false;info('Introduce la nueva contraseña.');report('Recuperación de contraseña','wait')}
  if(ev==='SIGNED_OUT'&&!recovery){stopRealtime();epoch++;member=null;rev=null;pending=0;movementBusy=false;source=null;window.__itechInventorySession?.();window.__itechModuleUI?.session();window.__itechCatalogUI?.session();window.__itechClearReport?.();window.__itechAcademyAccount?.(null);frozen=true;document.body.classList.add('itech-locked');auth.hidden=false;buttons.hidden=true;report('Sin sesión');}
 });
 const s=await api.auth.getSession();if(s.error)throw s.error;
 if(s.data.session&&!recovery){try{await authorize(s.data.session)}catch(e){info(e.message);report('Sesión no autorizada: '+e.message,'error')}}
 else if(!recovery){info('Inicia sesión para trabajar en la aplicación completa.');report('Inicia sesión para acceder al inventario compartido.','wait')}
 }catch(e){info('Error de conexión: '+e.message);report('Supabase no disponible. Los registros locales se conservan.','error')}
})();
})();