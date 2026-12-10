const fs=require('node:fs');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const html=fs.readFileSync('index.html','utf8');
const sw=fs.readFileSync('sw.js','utf8');
for(const name of ['unified.js','inventory.js','reports.js','categories.js','storage.js','sw.js']) {new vm.Script(fs.readFileSync(name,'utf8'),{filename:name});console.log('PASS syntax',name);}
for(const match of html.matchAll(/<script\b[^>]*\bsrc=["'](\.\/[^"']+)["']/g)){const asset=match[1];assert.ok(fs.existsSync(asset.split('?')[0]),'Missing '+asset);if(/(?:unified|inventory|reports|categories|storage)\.js/.test(asset))assert.ok(sw.includes(asset),'Cache version mismatch '+asset);console.log('PASS asset',asset);}
const publicVersion=html.match(/<meta name="itech-version" content="([^"]+)">/)?.[1];
assert.ok(publicVersion && html.includes('· '+publicVersion+'</div>') && sw.includes('MONITOR '+publicVersion+' */'),'Version markers must agree');
for (const script of html.matchAll(/<script\b[^>]*\bsrc=["'](\.\/[^"']+\.js\?v=\d+)["']/g)) {
  assert.ok(sw.includes("'"+script[1]+"'"), 'Missing offline asset '+script[1]);
}
const inventory=fs.readFileSync('inventory.js','utf8');for(const field of ['request.categoryId','request.description','request.location','request.expectedUpdatedAt'])assert.ok(inventory.includes(field),'Missing '+field);
console.log('PASS inventory request contract (static only)');

for(const id of ['p-categories','cat-list','cat-form','cat-search','cat-status','cat-save','cat-cancel','cat-refresh','cat-archived'])assert.ok(html.includes('id="'+id+'"'),'Missing category UI '+id);
console.log('PASS category panel wiring (static only)');

const {categoryMatch}=require('../reports.js');const tree=[{id:'a',parent_id:null},{id:'b',parent_id:'a'},{id:'c',parent_id:'b'},{id:'d',parent_id:null}];assert.equal(categoryMatch('c','a',tree),true);assert.equal(categoryMatch('d','a',tree),false);assert.equal(categoryMatch(null,'a',tree),false);assert.equal(categoryMatch('x','a',[{id:'x',parent_id:'y'},{id:'y',parent_id:'x'}]),false);console.log('PASS category hierarchy cases');

const locations=JSON.parse(fs.readFileSync('data/storage-locations.json','utf8'));assert.equal(locations.length,70);assert.equal(new Set(locations.map(x=>x.code)).size,70);for(const m of [1,2])assert.deepEqual(locations.filter(x=>x.module===m).map(x=>x.slot),Array.from({length:35},(_,i)=>i+1));assert.deepEqual(locations.filter(x=>x.status==='out_of_service').map(x=>x.code),['MOD2-05','MOD2-18','MOD2-31']);assert.ok(inventory.includes('request.storageLocationId'));console.log('PASS storage seed and UUID contract');

const qrContext=vm.createContext({encodeURIComponent});vm.runInContext(fs.readFileSync('qr-local.js','utf8'),qrContext);const qrSet=new Set();for(const loc of locations){const url='https://mustaki36.github.io/copan-itech-monitor/?storage='+loc.code;const data=qrContext.StorageQR.svgData(url);assert.ok(data.startsWith('data:image/svg+xml'));assert.ok(decodeURIComponent(data).includes('<svg'));qrSet.add(data)}assert.equal(qrSet.size,70);console.log('PASS 70 distinct local QR SVG outputs (not decoder validation)');


 // Exercise the actual inline dashboard selector with synthetic lifecycle records.
 const selector=html.match(/let latest=(printers\.map\(p=>\{[^\n]*?\}\)\.filter\(Boolean\));/);
 assert.ok(selector,'Missing health selector');
 const filter=html.match(/function modulePrinters\(records\)\{[\s\S]*?\n\}/);
 assert.ok(filter,'Missing module printer filter');
 const health=db=>vm.runInNewContext(filter[0]+';const printers=modulePrinters(db.printer);'+selector[1],{db});
 const printer=[{machine:'QA-PR'}], replacement=[{equipment:'QA-PR',date:'2026-12-09T12:00:00Z'}];
 const reading=(date,remaining,equipment='QA-PR')=>({equipment,date,remaining});
 const old=reading('2026-12-08T12:00:00Z',90), fresh=reading('2026-12-10T12:00:00Z',42);
 assert.equal(health({printer,replacement,inspection:[old]}).length,0);
 assert.equal(health({printer,replacement,inspection:[old,fresh]})[0].remaining,42);
 assert.equal(health({printer,replacement,inspection:[old,reading('2026-12-10T13:00:00Z',101),fresh]})[0].remaining,42);
 assert.equal(health({printer,replacement,inspection:[reading('2026-12-10T13:00:00Z',80,'OTHER')]}).length,0);
 assert.equal(health({printer,replacement:[],inspection:[old]})[0].remaining,90);
 assert.equal(health({printer:[{machine:'QA-PR',typeId:'other',isPrinter:false}],replacement:[],inspection:[fresh]}).length,0);
 console.log('PASS synthetic i-Tech health lifecycle selector (recorded replacement cutoff)');


const {projectModules,cancellationRequest}=require('../module-lifecycle.cjs');
const fixture={recordId:'cycle-1',equipment:'QA-PR',inventoryOperationId:'op-1',stockPart:'QA-SP'};
const projected=projectModules({replacement:[fixture,{...fixture,recordId:'cycle-2',moduleId:'asset-1',moduleSerial:'QA-SERIAL',voidedAt:'2026-12-10'},fixture]});
assert.equal(projected.rows[0].serial,null);
assert.equal(projected.rows[0].identityVerified,false);
assert.equal(projected.rows[1].status,'voided');
assert.equal(projected.rows[1].moduleId,'asset-1');
assert.equal(projected.conflicts.length,1);
assert.throws(()=>cancellationRequest(fixture,'physical_return','QA',''));
assert.equal(cancellationRequest(fixture,'documentary','QA','').kind,'documentary');
assert.equal(cancellationRequest(fixture,'physical_return','QA','RETURN-1').reference,'RETURN-1');
console.log('PASS isolated lifecycle projection and cancellation intent');
