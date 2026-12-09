const fs=require('node:fs');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const html=fs.readFileSync('index.html','utf8');
const sw=fs.readFileSync('sw.js','utf8');
for(const name of ['unified.js','inventory.js','reports.js','categories.js','sw.js']) {new vm.Script(fs.readFileSync(name,'utf8'),{filename:name});console.log('PASS syntax',name);}
for(const match of html.matchAll(/<script\b[^>]*\bsrc=["'](\.\/[^"']+)["']/g)){const asset=match[1];assert.ok(fs.existsSync(asset.split('?')[0]),'Missing '+asset);if(/(?:unified|inventory|reports|categories)\.js/.test(asset))assert.ok(sw.includes(asset),'Cache version mismatch '+asset);console.log('PASS asset',asset);}
const inventory=fs.readFileSync('inventory.js','utf8');for(const field of ['request.categoryId','request.description','request.location','request.expectedUpdatedAt'])assert.ok(inventory.includes(field),'Missing '+field);
console.log('PASS inventory request contract (static only)');

for(const id of ['p-categories','cat-list','cat-form','cat-search','cat-status','cat-save','cat-cancel','cat-refresh','cat-archived'])assert.ok(html.includes('id="'+id+'"'),'Missing category UI '+id);
console.log('PASS category panel wiring (static only)');

const {categoryMatch}=require('../reports.js');const tree=[{id:'a',parent_id:null},{id:'b',parent_id:'a'},{id:'c',parent_id:'b'},{id:'d',parent_id:null}];assert.equal(categoryMatch('c','a',tree),true);assert.equal(categoryMatch('d','a',tree),false);assert.equal(categoryMatch(null,'a',tree),false);assert.equal(categoryMatch('x','a',[{id:'x',parent_id:'y'},{id:'y',parent_id:'x'}]),false);console.log('PASS category hierarchy cases');
