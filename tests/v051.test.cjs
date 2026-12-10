/* Synthetic regression tests. No external requests or production writes.
 * Run: node tests/v051.test.cjs */
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const read=f=>fs.readFileSync(path.join(__dirname,'..',f),'utf8');
const code=read('unified.js'),html=read('index.html'),sw=read('sw.js'),reports=read('reports.js');
new Function(code);new Function(sw);new Function(reports);
for(const b of html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g))if(!b[1].includes('src='))new Function(b[2]);
for(const p of ['unified.js','inventory.js','reports.js']){const asset=html.match(new RegExp('\\./'+p.replace('.','\\.')+'\\?v=\\d+'))?.[0];assert(asset);assert(sw.includes(asset))}new Function(read('inventory.js'));
const idsSource=code.slice(code.indexOf('const ensureIds='),code.indexOf('const style='));
const realtimeSource=code.slice(code.indexOf('function requestRefresh(){'),code.indexOf('async function authorize(session){'));
const make=new Function('api','crypto',"const FIELDS=['printer','inspection','inventory','replacement'];let member={user_id:'QA'},rev=2,epoch=1,loading=false,pending=0,frozen=false,realtimeChannel=null,realtimeReady=false,refreshRequested=false;let pulls=0;const report=()=>{};const pull=async()=>{pulls++};"+idsSource+realtimeSource+"return {start:startRealtime,stop:stopRealtime,ids:ensureIds,pulls:()=>pulls,setPending:x=>pending=x,refresh:requestRefresh,queued:()=>refreshRequested};");
function fake(){const channels=[];let i=0;return{channels,crypto:{randomUUID:()=>String(++i)},api:{channel:()=>{const x={on:(e,f,fn)=>{x.callback=fn;return x},subscribe:fn=>{x.status=fn;return x}};channels.push(x);return x},removeChannel:async()=>{}}}}
const x=fake(),y=fake(),a=make(x.api,x.crypto),b=make(y.api,y.crypto);a.start();b.start();x.channels[0].status('SUBSCRIBED');y.channels[0].status('SUBSCRIBED');
const n=a.pulls(),n2=b.pulls();x.channels[0].callback({new:{revision:3}});y.channels[0].callback({new:{revision:3}});assert.equal(a.pulls(),n+1);assert.equal(b.pulls(),n2+1);
a.setPending(1);x.channels[0].callback({new:{revision:4}});assert(a.queued());assert.equal(a.pulls(),n+1);a.setPending(0);a.refresh();assert.equal(a.pulls(),n+2);
const before=b.pulls();b.stop();y.channels[0].callback({new:{revision:5}});assert.equal(b.pulls(),before);
const sample={printer:[{machine:'QA'}],inspection:[],inventory:[{part:'QA'}],replacement:[]};a.ids(sample);const id=sample.printer[0].recordId;a.ids(sample);assert.equal(sample.printer[0].recordId,id);assert.notEqual(id,sample.inventory[0].recordId);
const {buildReport,workbook,crc32,sheetXml}=require('../reports.js');
const fixture={revision:7,preparedBy:'QA',dataset:{printer:[{machine:'QA-01',model:'=1+1',ris:'123'}],inspection:[{equipment:'QA-01',remaining:'12.5'}],inventory:[{part:'TEST',quantity:'3'}],replacement:[]}};
const model=buildReport(fixture,'all','2026-12-09T12:00:00Z'),bytes=workbook(model),view=new DataView(bytes.buffer);
assert.equal(model.sections.length,4);assert.equal(model.sections[1].rows[0][2],12.5);assert.equal(model.sections[1].rows[0][3],'CRÍTICO');
assert.equal(view.getUint32(0,true),0x04034b50);assert.equal(view.getUint32(bytes.length-22,true),0x06054b50);assert.equal(view.getUint16(bytes.length-12,true),9);
assert(sheetXml(model.sections[0],model).includes('=1+1'));assert(!sheetXml(model.sections[0],model).includes('<f>'));
let pos=0,count=0;while(view.getUint32(pos,true)===0x04034b50){const size=view.getUint32(pos+18,true),nl=view.getUint16(pos+26,true),start=pos+30+nl;assert.equal(crc32(bytes.slice(start,start+size)),view.getUint32(pos+14,true));pos=start+size;count++}assert.equal(count,9);
const single=buildReport(fixture,'inventory');assert.equal(single.sections.length,1);const quantityColumn=single.sections[0].headers.indexOf('Cantidad disponible');assert.ok(quantityColumn>=0);assert.equal(single.sections[0].rows[0][quantityColumn],3);
console.log('PASS: syntax, version, two simulated clients, deferred refresh, stable IDs, Excel ZIP/CRC, numeric cells, formula safety and report selection.');

const compact=new Function(code.slice(code.indexOf('function compactState('),code.indexOf('function report(message,mode)'))+'return compactState;')();
const options={authorized:true,revision:2,pending:0,frozen:false,realtime:false,online:true,mode:'',warning:false};
for(const [patch,state,label] of [[{},'online','Consulta periódica'],[{realtime:true},'online','Realtime'],[{pending:2},'wait','Guardando'],[{frozen:true},'error','Revisar'],[{online:false},'error','Sin conexión'],[{warning:true},'wait','respaldos'],[{authorized:false,revision:null},'neutral','Sin sesión'],[{mode:'error'},'error','Revisar']]){const actual=compact({...options,...patch});assert.equal(actual.state,state);assert(actual.label.includes(label));}
console.log('PASS: 8 compact toolbar states.');

const moveCtx={...fixture,movements:[
 {kind:'receive',part:'QA',before_qty:10,delta:5,after_qty:15,revision:7,reference:'=unsafe'},
 {kind:'withdraw',part:'QA',before_qty:15,delta:-1,after_qty:14,revision:8},
 {kind:'transfer',part:'QA',before_qty:15,delta:-3,after_qty:12,revision:7}]};
const movementReport=buildReport(moveCtx,'movements');
assert.equal(movementReport.sections[0].rows.length,2);
assert.equal(buildReport(moveCtx,'receipts').sections[0].rows.length,1);
assert.equal(buildReport(moveCtx,'withdrawals').sections[0].rows.length,0);
assert.equal(buildReport(moveCtx,'transfers').sections[0].rows.length,1);
assert.equal(buildReport(moveCtx,'all').sections.length,5);
assert(workbook(movementReport).length>1000);assert(!sheetXml(movementReport.sections[0],movementReport).includes('<f>'));
console.log('PASS: movement report filters, immutable confirmed revision and XLSX.');

const moduleFixture = {
 ...fixture, dataset: {...fixture.dataset, replacement: [{recordId:'cycle',equipment:'QA-01'}]},
 moduleState: {revision:7, cycles:[{cycleId:'cycle',serial:'QA-SERIAL-42',status:'voided',
   cancellation:{kind:'physical_return',reason:'Unidad devuelta',reference:'QA-RET',at:'2026-12-01T16:00:00Z'}}]}
};
for(const selection of ['all','replacement']){
 const section=buildReport(moduleFixture,selection).sections.find(x=>x.key==='replacement');
 const cell = name => section.rows[0][section.headers.indexOf(name)];
 assert.equal(cell('Serie del módulo'),'QA-SERIAL-42');
 assert.equal(cell('Estado del ciclo'),'Anulado');
 assert.equal(cell('Tipo de anulación'),'Devolución física');
 assert.equal(cell('Referencia de anulación'),'QA-RET');
}
console.log('PASS serialized module and cancellation disposition in master and replacement reports.');

// PR-300 has one permanent identity and two distinct locations over time.
const printerId='00000000-0000-4000-8000-000000000300';
const current={machine:'PR-300',recordId:printerId,ris:'129'};
const baseline={printerId,pr:'PR-300',ris:'128',startedAt:null,observedAt:'2026-12-01T11:00:00Z',endedAt:'2026-12-02T11:00:00Z'};
const transfer={printerId,pr:'PR-300',ris:'129',fromRis:'128',startedAt:baseline.endedAt,actor:'QA',operationId:'transfer-1'};
const historical={equipment:current.machine,risAtEvent:'128'};
const archiveContext={revision:8,preparedBy:'QA',catalog:{revision:8,printers:[current],assignments:[baseline,transfer]},
 dataset:{printer:[current],inventory:[],inspection:[historical,{equipment:'PR-300'}],replacement:[historical]}};
const archive=buildReport(archiveContext,'all');
const section=key=>archive.sections.find(s=>s.key===key);
function reportCell(section,index,label){assert.ok(section.headers.includes(label),label);return section.rows[index][section.headers.indexOf(label)]}
for(const key of ['printer','inspection','replacement']){
 assert.equal(reportCell(section(key),0,'RIS actual'),'129');
 assert.equal(reportCell(section(key),0,'Identidad permanente del PR'),printerId);
}
assert.equal(section('printer').rows.length,1);
for(const key of ['inspection','replacement'])assert.equal(reportCell(section(key),0,'RIS de la intervención'),'128');
assert.equal(reportCell(section('inspection'),1,'RIS de la intervención'),'No registrado');
assert.equal(section('assignments').rows.length,2);
assert.equal(reportCell(section('assignments'),0,'Fecha y hora de instalación (AST)'),'No registrado');
assert.equal(section('printerTransfers').rows.length,1);
assert.equal(reportCell(section('printerTransfers'),0,'RIS de origen'),'128');
assert.equal(reportCell(section('printerTransfers'),0,'RIS asignado'),'129');
assert.throws(()=>buildReport({...archiveContext,revision:9},'printerTransfers'),/revisiones/);
assert.throws(()=>buildReport({...archiveContext,catalog:undefined},'assignments'),/sin confirmar/);
console.log('PASS historical/current RIS, permanent PR, unknown legacy data, assignment and transfer reports, revision mismatch');
const imported={...transfer,source:'legacy_transfer',operationId:null,actor:null};
const legacyTransfer=buildReport({...archiveContext,catalog:{...archiveContext.catalog,assignments:[baseline,imported]}},'printerTransfers').sections[0];
assert.equal(legacyTransfer.rows.length,1);
assert.equal(reportCell(legacyTransfer,0,'RIS de origen'),'128');
assert.equal(reportCell(legacyTransfer,0,'Identificador de movimiento'),'—');
assert.equal(reportCell(legacyTransfer,0,'Usuario que registró la asignación'),'—');
console.log('PASS documented legacy transfers retain unknown operation ID and actor');

// The PM report requires its own authorized snapshot. The master report stays available without it.
const pmContext={...archiveContext,pmExecution:{revision:8,entries:[
 {machine:'PR-300',printerId,plannedRis:'127',risAtEvent:'128',pmAction:'inspect',pmResult:'FAIL'},
 {machine:'PR-300',printerId:null,plannedRis:'127',risAtEvent:null,pmAction:'start'}
]}};
const pmSection=buildReport(pmContext,'pmExecution').sections[0];
assert.equal(reportCell(pmSection,0,'RIS planificado'),'127');
assert.equal(reportCell(pmSection,0,'RIS de la intervención'),'128');
assert.equal(reportCell(pmSection,0,'RIS actual'),'129');
assert.equal(reportCell(pmSection,0,'Identidad permanente del PR'),printerId);
assert.equal(reportCell(pmSection,1,'RIS de la intervención'),'No registrado');
assert.equal(reportCell(pmSection,1,'Identidad permanente del PR'),'—');
assert.equal(reportCell(pmSection,1,'RIS actual'),'129');
assert.throws(()=>buildReport(archiveContext,'pmExecution'),/revisión/);
assert(!buildReport(archiveContext,'all').sections.some(s=>s.key==='pmExecution'));
console.log('PASS dedicated PM report distinguishes plan, intervention and current RIS; previous events and permission separation');
