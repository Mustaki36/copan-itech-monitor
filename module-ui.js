/* Physical module identity, installation history and controlled replacement cancellation. */
(() => {
 'use strict';
 const element = (tag, text) => {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  return node;
 };
 const byId = id => document.getElementById(id);
 const replacements = byId('replacement'), inspections = byId('inspection');
 const form = byId('module-action'), list = byId('module-list');
 const status = byId('module-status'), result = byId('module-result');
 const context = () => window.__itechInventoryAPI?.context();
 const labels = {installed:'Instalado', ended:'Retirado', voided:'Anulado', unverified:'Identidad pendiente'};
 const date = value => new Date(value).toLocaleString('es-PR',{timeZone:'America/Puerto_Rico'});
 let owner = null, state = null, ticket = 0, editing = false, submitting = false;
 let cycles = new Map(), drawnRevision=null;
 const current=()=>!!state && state.revision===window.__itechModuleAPI?.revision();
 function notice(){
  if(current())return null;
  return status.textContent.startsWith('Trazabilidad no disponible')?status.textContent:'Pendiente de confirmar la trazabilidad de los módulos.';
 }

 function active(printer) {
  return [...cycles.values()].filter(row => row.printer===printer && row.status==='installed');
 }
 function describe(row) { return [row.part, row.serial].filter(Boolean).join(' · ') }
 function selectCycle(select, rows, emptyLabel) {
  const prior = select.value;
  select.replaceChildren(new Option(emptyLabel,''));
  for (const row of rows) select.add(new Option(describe(row),row.cycleId));
  if ([...select.options].some(o=>o.value===prior)) select.value=prior;
 }
 function controls() {
  const printer = replacements.elements.equipment.value;
  const installed = active(printer);
  const previous = replacements.elements.previousCycle;
  selectCycle(previous, installed, installed.length?'Selecciona la serie retirada':'Sin ciclo identificado en este PR');
  previous.required = !editing && installed.length>0;
  const selector = inspections.elements.moduleCycleId;
  const candidates = active(inspections.elements.equipment.value);
  selectCycle(selector, candidates,'Selecciona la serie inspeccionada');
  if (candidates.length===1) selector.value=candidates[0].cycleId;
  selector.required = candidates.length>0;
  byId('inspection-module-label').hidden=!candidates.length;
  const c = context();
  const unavailable = !c || c.owner!==owner || !current() || navigator.onLine===false;
  const submit = replacements.querySelector('button:not([type=button])');
  submit.disabled = submitting || unavailable || (!editing && (!state.canManage || c.busy || !!c.pending || c.invalidJournal));
 }
 function inspection(printer, cycleId) {
  if (!current() || owner!==context()?.owner) throw Error('Actualiza la trazabilidad antes de guardar la inspección.');
  if (!cycleId && !active(printer).length) return {moduleCycleId:undefined};
  const row = cycles.get(cycleId);
  if (!row || row.status!=='installed' || row.printer!==printer) throw Error('Selecciona un módulo instalado en este PR.');
  return {moduleId:row.moduleId,moduleCycleId:row.cycleId,moduleSerial:row.serial};
 }
 function observations(cycle) {
  return db.inspection.filter(item => item.moduleCycleId===cycle.cycleId && item.moduleId===cycle.moduleId &&
   item.remaining!=='' && item.remaining!=null && Number.isFinite(Number(item.remaining)) &&
   Number(item.remaining)>=0 && Number(item.remaining)<=100 && Number.isFinite(Date.parse(item.date)))
   .sort((a,b)=>Date.parse(b.date)-Date.parse(a.date));
 }
 function readingText(readings) {
  if (!readings.length) return 'Sin lectura manual vinculada a esta instalación.';
  const [last, previous] = readings;
  const age = Math.max(0,Math.floor((Date.now()-Date.parse(last.date))/86400000));
  let text='Lectura manual · Vida restante '+Number(last.remaining)+'% · '+date(last.date)+' · '+(age===0?'hace menos de 24 h':age+' días de antigüedad');
  if (previous) {
   const change=Number(last.remaining)-Number(previous.remaining);
   text+=' · Cambio desde la lectura anterior '+(change>0?'+':'')+Number(change.toFixed(1))+' puntos porcentuales';
  }
  return text+'.';
 }
 function draw() {
  list.replaceChildren();
  if (!current()) {
   drawnRevision=null;
   const message=notice();
   byId('bars').textContent=message;byId('analysis').textContent=message;
   byId('normal').textContent='—';byId('calendar-life').textContent=message;
   list.append(element('p',message));controls();return;
  }
  drawnRevision=state.revision;
  for (const row of cycles.values()) {
   const entry=element('article');
   entry.append(element('strong',[row.printer,'RIS '+(row.risAtEvent||'pendiente'),describe(row)||'Sin serie verificada'].join(' · ')),
    element('p',labels[row.status]+(row.installedAt?' · Instalación '+date(row.installedAt):'')+
     (row.endedAt?' · Fin '+date(row.endedAt):'')));
   if (row.moduleId) {
    const readings=observations(row);
    entry.append(element('p',readingText(readings)));
    if(readings.length){
     const history=element('details');
     history.append(element('summary','Historial de lecturas ('+readings.length+')'));
     for(const reading of readings){
      const description=[date(reading.date),Number(reading.remaining)+'%',reading.tech,reading.notes].filter(Boolean).join(' · ');
      history.append(element('p',description));
     }
     entry.append(history);
    }
    const legacy=db.inspection.filter(item=>item.equipment===row.printer && !item.moduleCycleId);
    if(legacy.length) entry.append(element('p','El PR tiene '+legacy.length+' lectura(s) histórica(s) sin serie atribuida.'));
   }
   if (row.cancellation) entry.append(element('p',(row.cancellation.kind==='physical_return'?'Devolución física':'Anulación documental')+
    ' · '+row.cancellation.reason+(row.cancellation.reference?' · Ref. '+row.cancellation.reference:'')+' · '+date(row.cancellation.at)));
   const detail=element('details');
   detail.append(element('summary','Identificadores y responsables'));
   for(const [name,value] of [[window.itechRecordFields.label('moduleCycleId'),row.cycleId],[window.itechRecordFields.label('moduleId'),row.moduleId],['Vínculo registrado por',row.linkedBy],
      ['Retiro registrado por',row.endedBy],['Anulación registrada por',row.cancellation?.actor],['Operación de anulación',row.cancellation?.operationId]]){
    if(value) detail.append(element('p',name+' · '+value));
   }
   entry.append(detail);list.append(entry);
  }
  if (state && !cycles.size) list.append(element('p','Todavía no hay ciclos de instalación registrados.'));
  controls();
 }
 function closeAction() {
  form.onsubmit=null;
  form.replaceChildren();
  form.hidden=true;
 }
 async function refresh() {
  const c=context();
  if (!c || owner!==c.owner) return;
  const requestTicket=++ticket;
  try {
   const next=await window.__itechModuleAPI.state();
   if (requestTicket!==ticket || owner!==context()?.owner) return;
   const changed=state?.revision!==next.revision || state?.canManage!==next.canManage || JSON.stringify(state?.testRecords)!==JSON.stringify(next.testRecords);
   state=next;
   cycles=new Map(next.cycles.map(row=>[row.cycleId,row]));
   status.textContent=state.canManage?'':'Consulta de módulos. Se requiere un supervisor autorizado para modificar instalaciones.';
   if(changed || drawnRevision!==state.revision)render();else controls();
  } catch(err) {
   if(requestTicket!==ticket || owner!==context()?.owner)return;
   state=null;cycles.clear();closeAction();status.textContent='Trazabilidad no disponible. '+err.message;
   render();
  }
 }
 function session() {
  ticket++;owner=context()?.owner||null;state=null;cycles.clear();editing=false;submitting=false;
  closeAction();result.textContent='';status.textContent=owner?'Consultando módulos…':'';
  // Clear all form values when identity changes, including pending serials and reasons.
  for(const recordForm of [replacements,inspections]){
   const cancel=recordForm.querySelector('button[type=button]');
   if(cancel&&!cancel.hidden)cancel.click();
   recordForm.reset();
  }
  editLegacy(false);render();
  if (owner) void refresh();
 }
 function writable() {
  const c=context();
  if (!c || c.owner!==owner || !current() || !state.canManage || c.busy || c.pending || c.invalidJournal || navigator.onLine===false)
   throw Error('Se requiere sesión de supervisor, conexión y sincronización confirmada.');
 }
 function ast(dateValue,timeValue) {
  if (!dateValue || !timeValue) throw Error('Indica fecha y hora de la intervención en Puerto Rico.');
  const timestamp=Date.parse(dateValue+'T'+timeValue+'-04:00');
  if (!Number.isFinite(timestamp) || timestamp>Date.now()) throw Error('Verifica la fecha y hora. La intervención debe haber ocurrido.');
  return new Date(timestamp).toISOString();
 }
 async function replace(item,stock) {
  writable();
  const serial=item.moduleSerial.trim();
  if(!serial)throw Error('Indica la serie física del módulo instalado.');
  const installedAt=ast(item.installedOn,item.installedTime);
  const installed=active(item.equipment);
  if(installed.length && !item.previousCycle)throw Error('Selecciona el ciclo que se retiró de este PR.');
  const previousCycle=item.previousCycle || null;
  if(previousCycle&&!installed.some(row=>row.cycleId===previousCycle))throw Error('El módulo seleccionado ya no está instalado.');
  const movement={action:'replacement',recordId:stock.recordId,reason:'Retiro por reemplazo de '+item.equipment,
   reference:'PR '+item.equipment+' · '+item.installedOn,
   replacement:{equipment:item.equipment,old:item.old,new:item.new,tech:item.tech,installedOn:item.installedOn}};
  const currentOwner=owner;
  submitting=true;controls();
  try {
   const outcome=await window.__itechModuleAPI.mutate({action:'module_replace',serial,installedAt,previousCycle,movement});
   if(currentOwner!==context()?.owner)throw Error('La sesión cambió. Consulta el historial de tu cuenta.');
   return outcome;
  } finally {submitting=false;controls()}
 }
 function addButton(parent,label,handler) {
  const button=element('button',label);button.type='button';button.onclick=handler;parent.append(button);return button;
 }
 function field(name,label,type,required=true) {
  const wrap=element('label',label), input=element(type==='select'?'select':'input');
  if(type!=='select')input.type=type;
  input.name=name;input.required=required;
  wrap.append(input);form.append(wrap);return input;
 }
 function openAction(action,record) {
  try{writable()}catch(err){result.textContent=err.message;return}
  closeAction();result.textContent='';form.hidden=false;
  const row=cycles.get(record.recordId);
  const heading={module_link:'Vincular serie física',module_end:'Cerrar instalación',module_cancel:'Anular reemplazo'}[action];
  form.append(element('h4',heading+' · '+record.equipment),element('p',[record.stockPart,row?.serial,record.installedOn].filter(Boolean).join(' · ')));
  if(action==='module_link'){
   field('serial','Serie física verificada','text').maxLength=200;
   field('time',window.itechRecordFields.label('installedTime'),'time');
  } else if(action==='module_end'){
   field('date','Fecha de retiro','date');
   field('time','Hora de retiro (Puerto Rico)','time');
  } else {
   const kind=field('kind','Efecto de la anulación','select');
   kind.add(new Option('Seleccionar efecto',''));
   kind.add(new Option('Documental · conserva el saldo','documentary'));
   if(record.inventoryOperationId)kind.add(new Option('Devolución física · restituye una unidad','physical_return'));
   field('reason','Motivo de anulación','text').maxLength=300;
   const reference=field('reference','Referencia de devolución o documento','text',false);reference.maxLength=150;
   kind.onchange=()=>{reference.required=kind.value==='physical_return'};
  }
  const accept=element('button',heading);accept.type='submit';form.append(accept);
  const back=addButton(form,'Volver',closeAction);
  const currentOwner=owner;
  form.onsubmit=async event=>{
   event.preventDefault();
   if(submitting || currentOwner!==context()?.owner)return;
   try{
    writable();
    const data=Object.fromEntries(new FormData(form));
    const request={action,cycleId:record.recordId};
    if(action==='module_link'){
     request.serial=data.serial.trim();
     if(!request.serial)throw Error('Indica la serie física.');
     request.installedAt=ast(record.installedOn,data.time);
    } else if(action==='module_end'){
     request.endedAt=ast(data.date,data.time);
    } else {
     request.kind=data.kind;request.reason=data.reason.trim();request.reference=data.reference.trim();
     if(!request.reason || (data.kind==='physical_return'&&!request.reference))throw Error('Completa el motivo y la referencia de devolución física.');
     const effect=data.kind==='physical_return'?'Se devolverá una unidad al inventario.':'El saldo de inventario se conservará.';
     if(!confirm('¿Anular el reemplazo de '+record.equipment+'? '+effect+' Motivo: '+request.reason))return;
    }
    submitting=true;accept.disabled=back.disabled=true;controls();
    const response=await window.__itechModuleAPI.mutate(request);
    if(currentOwner!==context()?.owner)return;
    closeAction();result.textContent='Operación confirmada.'+(response.refreshed?'':' Recarga la revisión del servidor.');
   }catch(err){if(currentOwner===context()?.owner)result.textContent=err.message}
   finally{if(currentOwner===context()?.owner){submitting=false;accept.disabled=back.disabled=false;controls()}}
  };
  form.scrollIntoView({block:'nearest'});
  form.querySelector('input,select')?.focus({preventScroll:true});
 }
 function card(parent,record) {
  const row=cycles.get(record.recordId);
  if (!row || !current())return;
  parent.append(element('p',(labels[row.status]||'')+(row.serial?' · '+row.serial:'')));
  if(!state?.canManage || row.status==='voided')return;
  if(row.status==='unverified' && record.installedOn && record.stockPart)
   addButton(parent,'Vincular serie física',()=>openAction('module_link',record));
  if(row.status==='installed')addButton(parent,'Cerrar instalación',()=>openAction('module_end',record));
  addButton(parent,'Anular reemplazo',()=>openAction('module_cancel',record));
 }
 function editLegacy(value) {
  editing=value;
  for(const label of replacements.querySelectorAll('[data-new-module]')){
   label.hidden=value;label.querySelector('input,select').disabled=value;
  }
  controls();
 }
 function healthData() {
  if(!current())return {...db,inspection:[],replacement:[]};
  // Keep audit history intact. Cancelled events do not reset the printer dashboard.
  const replacement=db.replacement.filter(row=>cycles.get(row.recordId)?.status!=='voided')
   .map(row=>{const cycle=cycles.get(row.recordId);return cycle?.installedAt?{...row,date:cycle.installedAt}:row});
  const trackedPrinters=new Set([...cycles.values()].filter(c=>c.moduleId).map(c=>c.printer));
  const inspection=db.inspection.filter(row=>row.moduleCycleId ?
   cycles.get(row.moduleCycleId)?.status==='installed' : !trackedPrinters.has(row.equipment));
  return {...db,replacement,inspection};
 }
 function cleanupControl(parent,kind,item,feedback) {
  if(!current() || !state.canManage || !state.testRecords?.some(r=>r.kind===kind && r.recordId===item.recordId))return;
  const label=item.part||item.equipment||item.machine||item.recordId;
  const effect=kind==='inventory'?'Se dará de baja el saldo de prueba de '+item.quantity+' y se archivará esta fila. El historial se conserva.':
   kind==='replacement'&&(item.inventoryOperationId||cycles.get(item.recordId)?.moduleId)?'Se registrará una anulación documental. El saldo se conserva.':
   'Se retirará únicamente el registro seleccionado y se guardará una copia para auditoría.';
  const btn=addButton(parent,'Eliminar registro de prueba',async()=>{
   const selectedOwner=owner;
   try{
    writable();
    const reason=prompt('Motivo de la baja documental de '+label+' (máximo 160 caracteres):');
    if(reason===null)return;
    const detail=reason.trim();
    if(!detail||detail.length>160)throw Error('Escribe un motivo de 1 a 160 caracteres.');
    if(!confirm(label+' · '+effect+' ¿Confirmas la baja por «'+detail+'»?'))return;
    btn.disabled=true;
    const response=await window.__itechModuleAPI.mutate({action:'retire_test',kind,recordId:item.recordId,reason:detail});
    if(selectedOwner===context()?.owner)feedback.textContent='Baja de prueba confirmada · Recibo '+response.result.operationId;
   }catch(err){if(selectedOwner===context()?.owner)feedback.textContent=err.message}
   finally{btn.disabled=false}
  });
 }
 window.__itechModuleUI={cleanupControl,notice,replace,inspection,controls,card,refresh,session,editing:editLegacy,healthData,
  canManage:()=>current() && owner===context()?.owner && state.canManage,
  protectedCycle:id=>cycles.has(id)&&cycles.get(id).status!=='unverified',
  calendarEligible(record){
   if(!current())return false;
   const row=cycles.get(record.recordId);
   if(row?.status==='installed')return true;
   if(row?.status==='ended'||row?.status==='voided')return false;
   return ![...cycles.values()].some(c=>c.printer===record.equipment && c.moduleId);
  }};
 replacements.elements.equipment.addEventListener('change',controls);
 inspections.elements.equipment.addEventListener('change',controls);
 byId('module-refresh').onclick=refresh;
 const priorRender=render;render=function(){priorRender();draw()};
 // Lifecycle RPCs bump the shared revision. Polling additionally covers permission changes.
 setInterval(()=>{if(!document.hidden && owner && !submitting)void refresh()},9000);
 document.addEventListener('visibilitychange',()=>{if(!document.hidden && owner)void refresh()});
 session();
})();
