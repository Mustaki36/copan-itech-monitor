const fs=require('node:fs');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const html=fs.readFileSync('index.html','utf8');
const sw=fs.readFileSync('sw.js','utf8');
for(const name of ['unified.js','inventory.js','reports.js','categories.js','sw.js']) {new vm.Script(fs.readFileSync(name,'utf8'),{filename:name});console.log('PASS syntax',name);}
for(const match of html.matchAll(/<script\b[^>]*\bsrc=["'](\.\/[^"']+)["']/g)){const asset=match[1];assert.ok(fs.existsSync(asset.split('?')[0]),'Missing '+asset);if(/(?:unified|inventory|reports|categories)\.js/.test(asset))assert.ok(sw.includes(asset),'Cache version mismatch '+asset);console.log('PASS asset',asset);}
const inventory=fs.readFileSync('inventory.js','utf8');for(const field of ['request.category','request.description','request.location','request.expectedUpdatedAt'])assert.ok(inventory.includes(field),'Missing '+field);
console.log('PASS inventory request contract (static only)');

for(const id of ['p-categories','cat-list','cat-form','cat-search','cat-status','cat-save','cat-cancel','cat-refresh','cat-archived'])assert.ok(html.includes('id="'+id+'"'),'Missing category UI '+id);
console.log('PASS category panel wiring (static only)');
