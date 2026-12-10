/* COPAN i-TECH MONITOR v0.02.4-dev | confirmed-revision reporting */
(function(){
'use strict';
const fields = typeof module === 'object' && module.exports ? require('./record-fields.js') : window.itechRecordFields;
const columns = keys => keys.split(' ').map(key => [key, fields.label(key)]);
const schema={
 printer:{title:'Catálogo maestro de PR',sheet:'Equipos',cols:columns('machine currentRis model serial date printerId updatedAt printerStatus currentPrType')},
 inspection:{title:'Inspecciones y Estado de Módulos',sheet:'Inspecciones',cols:columns('equipment risAtEvent remaining state tech notes date recordId moduleId moduleCycleId moduleSerial updatedAt currentRis printerId')},
 inventory:{title:'Inventario de Piezas y Repuestos',sheet:'Inventario',cols:columns('part category description quantity location locker locationDetail date updatedAt stockStatus recordId')},
 replacement:{title:'Reemplazos e Instalaciones',sheet:'Reemplazos',cols:columns('equipment risAtEvent old new stockPart stockSource tech installedOn date inventoryOperationId recordId moduleId moduleSerial cycleStatus cycleEndedAt cancelKind cancelReason cancelReference cancelledAt installedAt updatedAt currentRis printerId')},
 pmExecution:{title:'Ejecución de mantenimiento preventivo',sheet:'Ejecución PM',cols:columns('occurred_at orderId plan pmAction machine printerId plannedRis risAtEvent currentRis pmTask pmResult pmActor pmEvidence')},
 assignments:{title:'Historial de asignaciones de PR',sheet:'Asignaciones PR',cols:columns('machine printerId assignedRis startedAt endedAt observedAt assignmentStatus assignmentOrigin actor currentPrType')},
 printerTransfers:{title:'Traslados de PR',sheet:'Traslados PR',cols:columns('machine printerId fromRis assignedRis startedAt actor operation_id currentPrType')},
 movements:{title:'Historial de Movimientos',sheet:'Movimientos',cols:columns('occurred_at kind part location locker drawer before_qty delta after_qty actor_name reason reference revision operation_id reverse_of')}
};
function categoryMatch(id,target,rows){const seen=new Set();while(id&&!seen.has(id)){if(id===target)return true;seen.add(id);id=rows.find(x=>x.id===id)?.parent_id}return false}
const categoryNames=['printer','inspection','inventory','replacement'];
const movementSelections={movements:['Historial consolidado','Movimientos',null],receipts:['Recepciones de piezas','Recepciones',['receive','new']],withdrawals:['Retiros de piezas','Retiros',['withdraw','replacement']],transfers:['Transferencias de piezas','Transferencias',['transfer']],adjustments:['Ajustes y correcciones','Ajustes',['adjust','edit','archive','reactivate','reverse']]};
const movementKinds={opening:'Saldo de apertura',receive:'Recepción',withdraw:'Retiro',transfer:'Transferencia',adjust:'Ajuste físico',new:'Nueva ubicación',edit:'Corrección de datos',archive:'Archivado',reactivate:'Reactivado',reverse:'Reversión',replacement:'Retiro por reemplazo'};
const numeric=new Set(['remaining','quantity','before_qty','delta','after_qty','revision']);
const value=(x,k)=>{
 if(k==='pmAction')return {start:'Inicio',inspect:'Inspección',review:'Envío a revisión',close:'Cierre'}[x[k]]||x[k];
 if(k==='printerStatus')return String(x.archived)==='true'?'Archivado':'Activo';
 if(k==='stockStatus')return String(x.archived)==='true'?'ARCHIVADA':'ACTIVA';
 if(k==='kind')return movementKinds[x[k]]||String(x[k]||'—');
 if(k==='state'){const n=Number(x.remaining);return x.remaining==null||x.remaining===''||!Number.isFinite(n)?'SIN LECTURA':n<=15?'CRÍTICO':n<=30?'PREVENTIVO':'NORMAL'}
 if(k==='stockSource'&&x[k]){try{const a=JSON.parse(x[k]);if(Array.isArray(a))return a.filter(Boolean).join(' / ')}catch{}}
 if(numeric.has(k)&&x[k]!=null&&x[k]!==''&&Number.isFinite(Number(x[k])))return Number(x[k]);
 if(x[k]==null||x[k]===''){
  if(k==='risAtEvent'||k==='startedAt')return 'No registrado';
  if(k==='currentRis')return x.printerId?'Sin asignar':'Sin verificar';
  return '—';
 }
 if(['date','updatedAt','occurred_at','installedAt','cycleEndedAt','cancelledAt','startedAt','endedAt','observedAt'].includes(k)&&Number.isFinite(Date.parse(x[k])))return new Date(x[k]).toLocaleString('es-PR',{timeZone:'America/Puerto_Rico'});
 return String(x[k]);
};
function reportRows(ctx,kind){
 // The workspace retains the legacy storage key for all PR assets.
 const assets=ctx.catalog?.prs||ctx.catalog?.printers||ctx.dataset.printer||[];
 const byId=new Map(assets.map(asset=>[asset.recordId,asset]));
 const typeLabels=new Map((ctx.catalog?.prTypes||[]).map(type=>[type.recordId,type.label]));
 function currentType(asset){
  if(!asset)return null;
  return typeLabels.get(asset.typeId)||(!asset.typeId&&asset.isPrinter!==false?'Printer':null);
 }
 if(kind==='pmExecution'){
  if(!Array.isArray(ctx.pmExecution?.entries)||ctx.pmExecution.revision!==ctx.revision)throw Error('La revisión de mantenimiento cambió. Vuelve a crear el reporte.');
  const byCode=new Map(assets.map(p=>[p.machine.trim().toUpperCase(),p]));
  return ctx.pmExecution.entries.map(event=>{
   const current=event.printerId?byId.get(event.printerId):byCode.get(event.machine?.trim().toUpperCase());
   return {...event,currentRis:current?current.ris||'Sin asignar':'Sin verificar'};
  });
 }
 if(kind==='printer')return assets.map(p=>({...p,currentRis:p.ris,printerId:p.recordId,currentPrType:currentType(p)}));
 if(kind==='assignments'||kind==='printerTransfers'){
  const intervals=ctx.catalog?.assignments;
  if(!Array.isArray(intervals))throw Error('Historial de asignaciones sin confirmar');
  return intervals.filter(a=>kind==='assignments'||(a.fromRis&&(a.source==='legacy_transfer'||a.source==='transfer'||a.operationId))).map(a=>({
   machine:a.pr,printerId:a.prId||a.printerId,currentPrType:currentType(byId.get(a.prId||a.printerId)),fromRis:a.fromRis,assignedRis:a.ris,startedAt:a.startedAt,endedAt:a.endedAt,
   observedAt:a.observedAt,assignmentStatus:a.endedAt?'Finalizada':'Vigente',actor:a.actor,
   assignmentOrigin:a.source==='legacy_transfer'?'Traslado documentado antes de migrar':a.operationId?(a.fromRis?'Traslado':'Asignación inicial'):'Asignación observada al migrar',
   operation_id:a.operationId
  }));
 }
 if(kind!=='inspection'&&kind!=='replacement')return ctx.dataset[kind];
 const byPr=new Map(assets.map(p=>[p.machine,p]));
 function identity(row){
  const savedId=row.prId||row.printerId;
  const asset=savedId?byId.get(savedId):byPr.get(row.equipment);
  return {...row,printerId:savedId||asset?.recordId,currentRis:asset?asset.ris||'Sin asignar':'Sin verificar'};
 }
 const labels={installed:'Instalado',ended:'Finalizado',voided:'Anulado',unverified:'Identidad sin verificar'};
 const types={documentary:'Documental',physical_return:'Devolución física'};
 const cycles=new Map((ctx.moduleState?.cycles||[]).map(cycle=>[cycle.cycleId,cycle]));
 if(kind==='inspection')return ctx.dataset.inspection.map(row=>{
  const cycle=cycles.get(row.moduleCycleId);
  return {...identity(row),moduleSerial:cycle&&cycle.moduleId===row.moduleId?cycle.serial:null};
 });
 return ctx.dataset.replacement.map(row=>{
  const cycle=cycles.get(row.recordId);
  if(!cycle)return {...identity(row),cycleStatus:'Ciclo sin verificar'};
  const cancel=cycle.cancellation;
  return {...identity(row),moduleId:cycle.moduleId,moduleSerial:cycle.serial,cycleStatus:labels[cycle.status],
   installedAt:cycle.installedAt,cycleEndedAt:cycle.endedAt,cancelKind:types[cancel?.kind],cancelReason:cancel?.reason,
   cancelReference:cancel?.reference,cancelledAt:cancel?.at};
 });
}
function buildReport(ctx,selection,at=new Date().toISOString()){
 if(!ctx||!ctx.dataset||!Number.isFinite(Number(ctx.revision)))throw Error('Sin revisión confirmada');
 if(ctx.catalog && (ctx.catalog.revision==null||Number(ctx.catalog.revision)!==Number(ctx.revision)))throw Error('Las revisiones de catálogo y registros son diferentes. Vuelve a crear el reporte.');
 const catalogSections=['assignments','printerTransfers'];
 const selected=selection==='all'?[...categoryNames,...(ctx.catalog?catalogSections:[])]:[selection];
 let sections,title;
 if(Object.hasOwn(movementSelections,selection)){
  if(!Array.isArray(ctx.movements))throw Error('Historial de movimientos no confirmado');
  const [heading,sheet,types]=movementSelections[selection], cols=schema.movements.cols;
  const records=ctx.movements.filter(x=>Number(x.revision)<=Number(ctx.revision)&&(!types||types.includes(x.kind)));
  title=heading;sections=[{key:'movements',title:heading,sheet,headers:cols.map(c=>c[1]),rows:records.map(x=>cols.map(c=>value(x,c[0])))}];
 }else{
  if(selected.some(k=>k!=='pmExecution'&&!catalogSections.includes(k)&&(!categoryNames.includes(k)||!Array.isArray(ctx.dataset[k]))))throw Error('Tipo de reporte inválido');
  title=selection==='all'?'Reporte Maestro':schema[selection].title;
  sections=selected.map(k=>({key:k,title:schema[k].title,sheet:schema[k].sheet,headers:schema[k].cols.map(c=>c[1]),rows:reportRows(ctx,k).map(r=>schema[k].cols.map(c=>value(r,c[0])))}));
  if(selection==='all'&&Array.isArray(ctx.movements)){const m=buildReport(ctx,'movements',at);sections.push(...m.sections)}
 }
 return {title,revision:Number(ctx.revision),preparedBy:String(ctx.preparedBy||'Usuario autorizado'),generatedAt:at,sections};
}
const dateLabel=r=>new Date(r.generatedAt).toLocaleString('es-PR',{timeZone:'America/Puerto_Rico'});
const xml=s=>String(s??'').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]/g,'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&apos;');
const utf8=s=>typeof TextEncoder==='function'?new TextEncoder().encode(s):Uint8Array.from(unescape(encodeURIComponent(s)),c=>c.charCodeAt(0));
const col=n=>{let s='';for(n++;n;n=Math.floor((n-1)/26))s=String.fromCharCode(65+(n-1)%26)+s;return s};
const decl='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const ns='http://schemas.openxmlformats.org/spreadsheetml/2006/main';
function sheetXml(section,r){
 const meta=[['COPAN | i-TECH MONITOR'],[section.title],['Revisión confirmada: '+r.revision,'Generado (AST): '+dateLabel(r)],['Preparado por: '+r.preparedBy],section.headers,...section.rows];
 const rows=meta.map((row,i)=>'<row r="'+(i+1)+'">'+row.map((v,j)=>{
  const ref=col(j)+(i+1),style=i===0?1:i===4?2:i<4?3:0;
  // Inline strings, never formula cells: protects against spreadsheet formula injection.
  return typeof v==='number'&&Number.isFinite(v)?'<c r="'+ref+'" s="'+style+'"><v>'+v+'</v></c>':'<c r="'+ref+'" t="inlineStr" s="'+style+'"><is><t xml:space="preserve">'+xml(v)+'</t></is></c>';
 }).join('')+'</row>').join('');
 return decl+'<worksheet xmlns="'+ns+'"><sheetViews><sheetView workbookViewId="0"><pane ySplit="5" topLeftCell="A6" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>'+section.headers.map((h,i)=>'<col min="'+(i+1)+'" max="'+(i+1)+'" width="'+(h==='Observaciones'?42:h===fields.label('recordId')?39:h.includes('Fecha')?26:Math.max(18,Math.min(32,h.length+5)))+'" customWidth="1"/>').join('')+'</cols><sheetData>'+rows+'</sheetData><autoFilter ref="A5:'+col(section.headers.length-1)+Math.max(5,meta.length)+'"/><pageMargins left="0.25" right="0.25" top="0.5" bottom="0.5" header="0.2" footer="0.2"/></worksheet>';
}
const styles=decl+'<styleSheet xmlns="'+ns+'"><fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="16"/><color rgb="FF123654"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF123654"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
const crc32=bytes=>{let c=0xffffffff;for(const b of bytes){c^=b;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0)}return (c^0xffffffff)>>>0};
function zip(files){
 const blocks=[],central=[];let offset=0,centralLength=0;
 function record(n,fn){const a=new Uint8Array(n);fn(new DataView(a.buffer));return a}
 for(const [name,content] of Object.entries(files)){
  const n=utf8(name),data=utf8(content),crc=crc32(data);
  const local=record(30,v=>{v.setUint32(0,0x04034b50,true);v.setUint16(4,20,true);v.setUint16(6,0x800,true);v.setUint16(12,33,true);v.setUint32(14,crc,true);v.setUint32(18,data.length,true);v.setUint32(22,data.length,true);v.setUint16(26,n.length,true)});
  const entry=record(46,v=>{v.setUint32(0,0x02014b50,true);v.setUint16(4,20,true);v.setUint16(6,20,true);v.setUint16(8,0x800,true);v.setUint16(14,33,true);v.setUint32(16,crc,true);v.setUint32(20,data.length,true);v.setUint32(24,data.length,true);v.setUint16(28,n.length,true);v.setUint32(42,offset,true)});
  blocks.push(local,n,data);central.push(entry,n);offset+=local.length+n.length+data.length;centralLength+=entry.length+n.length;
 }
 const end=record(22,v=>{v.setUint32(0,0x06054b50,true);v.setUint16(8,central.length/2,true);v.setUint16(10,central.length/2,true);v.setUint32(12,centralLength,true);v.setUint32(16,offset,true)});
 const bytes=new Uint8Array(offset+centralLength+end.length);let pos=0;for(const b of [...blocks,...central,end]){bytes.set(b,pos);pos+=b.length}return bytes;
}
function workbook(r){
 const sections=r.sections,rel='http://schemas.openxmlformats.org/officeDocument/2006/relationships',pkg='http://schemas.openxmlformats.org/package/2006/relationships';
 const files={
 '[Content_Types].xml':decl+'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'+sections.map((_,i)=>'<Override PartName="/xl/worksheets/sheet'+(i+1)+'.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join('')+'</Types>',
 '_rels/.rels':decl+'<Relationships xmlns="'+pkg+'"><Relationship Id="rId1" Type="'+rel+'/officeDocument" Target="xl/workbook.xml"/></Relationships>',
 'xl/workbook.xml':decl+'<workbook xmlns="'+ns+'" xmlns:r="'+rel+'"><sheets>'+sections.map((s,i)=>'<sheet name="'+xml(s.sheet)+'" sheetId="'+(i+1)+'" r:id="rId'+(i+1)+'"/>').join('')+'</sheets></workbook>',
 'xl/_rels/workbook.xml.rels':decl+'<Relationships xmlns="'+pkg+'">'+sections.map((_,i)=>'<Relationship Id="rId'+(i+1)+'" Type="'+rel+'/worksheet" Target="worksheets/sheet'+(i+1)+'.xml"/>').join('')+'<Relationship Id="rId'+(sections.length+1)+'" Type="'+rel+'/styles" Target="styles.xml"/></Relationships>',
 'xl/styles.xml':styles
 };
 sections.forEach((s,i)=>{files['xl/worksheets/sheet'+(i+1)+'.xml']=sheetXml(s,r)});
 return zip(files);
}
if(typeof module==='object'&&module.exports){module.exports={buildReport,workbook,crc32,sheetXml,categoryMatch};return}
const $=id=>document.getElementById(id),select=$('report-type'),preview=$('report-preview'),root=$('report'),status=$('report-ready'),pdf=$('print-report'),excel=$('excel-report');
const catFilter=element('select');catFilter.setAttribute('aria-label','Categoría del reporte');const catLabel=element('label','Filtrar inventario por categoría');catLabel.append(catFilter);select.after(catLabel);catFilter.add(new Option('Todas las categorías',''));let reportCats=[];async function loadCats(){const owner=context()?.owner;if(!owner)return;try{const rows=await window.__itechCategoryAPI.list();if(context()?.owner!==owner)return;reportCats=rows;const old=catFilter.value;catFilter.replaceChildren(new Option('Todas las categorías',''));for(const c of rows)catFilter.add(new Option(c.name,c.id));catFilter.value=old;if(catFilter.selectedIndex<0)catFilter.selectedIndex=0}catch(e){status.textContent='Catálogo no disponible: '+e.message}}catFilter.onfocus=loadCats;catFilter.onchange=()=>clear();
const storageReport=element('select');const storageLabel=element('label','Ubicación física del reporte');storageLabel.append(storageReport);catLabel.after(storageLabel);storageReport.add(new Option('Todas las ubicaciones',''));storageReport.onfocus=()=>{const old=storageReport.value;storageReport.replaceChildren(new Option('Todas las ubicaciones',''));const rows=context()?.dataset?.inventory||[];for(const m of [...new Set(rows.map(x=>x.location).filter(Boolean))].sort()){storageReport.add(new Option(m,JSON.stringify([m])));for(const d of [...new Set(rows.filter(x=>x.location===m).map(x=>x.locationDetail).filter(Boolean))])storageReport.add(new Option(m+' / Gaveta '+d,JSON.stringify([m,d])))}if([...storageReport.options].some(x=>x.value===old))storageReport.value=old};storageReport.onchange=()=>clear();
let snapshot=null,snapshotOwner=null,reportTicket=0;
function clear(){reportTicket++;snapshot=null;snapshotOwner=null;preview.hidden=true;root.replaceChildren();pdf.disabled=excel.disabled=true}
function element(tag,text){const e=document.createElement(tag);if(text!=null)e.textContent=text;return e}
function draw(r){
 root.replaceChildren();$('report-title').textContent=r.title;
 const meta=element('p','Revisión confirmada: '+r.revision+' | Generado (AST): '+dateLabel(r)+' | Preparado por: '+r.preparedBy);meta.className='report-meta';root.append(meta);
 for(const s of r.sections){
  root.append(element('h3',s.title+' ('+s.rows.length+')'));
  if(!s.rows.length){root.append(element('p','Sin registros en esta revisión.'));continue}
  // Stacked record cards are readable in PDF and on a small phone; Excel uses columns.
  for(const row of s.rows){const card=element('div');card.className='report-record';for(let i=0;i<s.headers.length;i++){if(s.headers[i]===fields.label('recordId'))continue;const cell=element('div');cell.append(element('strong',s.headers[i]+': '),document.createTextNode(String(row[i])));card.append(cell)}root.append(card)}
 }
 root.append(element('p','Documento interno | COPAN Engineering & Maintenance | iBELLEVeraLAB | Revisión '+r.revision));
 preview.hidden=false;pdf.disabled=excel.disabled=false;
}
function context(){return window.__itechReportContext?.()||null}
select.onchange=()=>{clear();status.textContent='Selecciona Crear Reporte para consultar la revisión confirmada.'};
$('create-report').onclick=async()=>{
 clear();const ticket=reportTicket,selection=select.value,btn=$('create-report');
 btn.disabled=true;status.textContent='Consultando revisión confirmada…';
 try{
  const ctx=context();if(!ctx)throw Error('Inicia sesión y espera la confirmación de los cambios antes de generar el reporte.');
  if(selection==='pmExecution'){
   ctx.pmExecution=await window.__itechPMReports.execution();
   if(ticket!==reportTicket||context()?.owner!==ctx.owner)return;
  }
  if(['all','printer','assignments','printerTransfers'].includes(selection)){
   ctx.catalog=await window.__itechCatalogAPI.state();
   if(ticket!==reportTicket||context()?.owner!==ctx.owner)return;
   if(!Array.isArray(ctx.catalog?.assignments)||!Array.isArray(ctx.catalog?.prs)||!Array.isArray(ctx.catalog?.prTypes))throw Error('Catálogo de equipos sin confirmar.');
  }
  const needsCycles=(['all','replacement'].includes(selection)&&ctx.dataset.replacement.length>0)
    ||(['all','inspection'].includes(selection)&&ctx.dataset.inspection.some(row=>row.moduleCycleId));
  if(needsCycles){
   const state=await window.__itechModuleAPI.state();
   if(ticket!==reportTicket||context()?.owner!==ctx.owner)return;
   if(state.revision==null||Number(state.revision)!==Number(ctx.revision))
    throw Error('El ciclo cambió durante la consulta. Actualiza los datos y vuelve a crear el reporte.');
   ctx.moduleState=state;
  }
  if(selection==='all'||Object.hasOwn(movementSelections,selection)){
   const service=window.__itechInventoryAPI;if(!service)throw Error('Servicio de movimientos no disponible');
   const rows=[];let cursor=null;do{
    const page=await service.history({before:cursor,limit:250,maxRevision:ctx.revision});
    if(ticket!==reportTicket||context()?.owner!==ctx.owner)return;
    rows.push(...page.rows);
    if(rows.length>25000)throw Error('Historial superior a 25,000 líneas; solicita una exportación controlada');
    if(page.next!=null&&cursor!==null&&Number(page.next)>=Number(cursor))throw Error('Cursor de historial inválido');
    cursor=page.next;
   }while(cursor!=null);
   ctx.movements=rows;
  }
  if(ticket!==reportTicket||context()?.owner!==ctx.owner)return;
  if(selection==='inventory'&&catFilter.value){const target=catFilter.value;ctx.dataset={...ctx.dataset,inventory:ctx.dataset.inventory.filter(x=>categoryMatch(x.categoryId,target,reportCats))};}if(selection==='inventory'&&storageReport.value){const [m,d]=JSON.parse(storageReport.value);ctx.dataset={...ctx.dataset,inventory:ctx.dataset.inventory.filter(x=>x.location===m&&(d===undefined||x.locationDetail===d))}}snapshot=buildReport(ctx,selection);snapshotOwner=ctx.owner;draw(snapshot);
  status.textContent='Reporte generado a partir de la revisión '+snapshot.revision+'. Puedes imprimirlo o exportarlo a Excel.';
 }catch(e){if(ticket===reportTicket){clear();status.textContent=e.message}}
 finally{btn.disabled=false}
};
function allowed(){const c=context();if(!snapshot||!c||c.owner!==snapshotOwner){clear();status.textContent='El reporte requiere una sesión y revisión confirmadas. Créalo nuevamente.';return false}return true}
pdf.onclick=()=>{if(allowed())window.print()};
excel.onclick=()=>{if(!allowed())return;try{const data=workbook(snapshot),url=URL.createObjectURL(new Blob([data],{type:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'})),a=element('a');a.href=url;a.download='COPAN-iTECH-'+select.value+'-R'+snapshot.revision+'-'+snapshot.generatedAt.slice(0,10)+'.xlsx';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);status.textContent='Excel generado · revisión '+snapshot.revision}catch(e){status.textContent='No se pudo generar Excel: '+e.message}};
window.__itechClearReport=clear;
})();