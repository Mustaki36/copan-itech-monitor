const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
class Node {
 constructor(tag='div'){this.tag=tag;this.children=[];this.options=[];this.dataset={};this.value='';this.checked=false;this.hidden=false;this.disabled=false;this.isConnected=true;}
 append(...nodes){this.children.push(...nodes)}
 after(n){this.afterNode=n} before(n){this.beforeNode=n}
 replaceChildren(...nodes){this.children=nodes;this.options=nodes.filter(n=>n.tag==='option');this.value=this.options[0]?.value||''}
 add(n){this.options.push(n);if(this.options.length===1)this.value=n.value}
 querySelectorAll(){return []}
 setAttribute(k,v){this[k]=v} closest(){return this} scrollIntoView(){} focus(){}
}
const nodes=new Map(),get=id=>{if(!nodes.has(id))nodes.set(id,new Node());return nodes.get(id)};
const document={getElementById:get,createElement:t=>new Node(t)};
let state=null;
const listeners=new Map();
const window={__itechInventoryAPI:{context:()=>state},addEventListener(type,handler){assert.equal(typeof handler,'function');listeners.set(type,handler)}};
const sandbox={document,window,Option:function(text,value){this.tag='option';this.textContent=text;this.value=value},setInterval:()=>0,render:()=>{}};
vm.runInNewContext(fs.readFileSync('inventory.js','utf8'),sandbox);
assert.equal(typeof listeners.get('itech-storage-changed'),'function');
listeners.get('itech-storage-changed')();
const add=get('imc-add'),receive=add.afterNode;
assert.match(add.textContent,/Registrar nueva pieza/);assert.equal(receive.textContent,'Recibir mercancía');assert.equal(receive.disabled,true);
state={inventory:[{recordId:'a',part:'QA-1',quantity:3,location:'QA'},{recordId:'b',part:'QA-2',quantity:0,location:'QA',archived:true}]};
window.__itechInventoryRefresh();assert.equal(receive.disabled,false);receive.onclick();
const select=get('imc-editor').children[1].children[0];assert.equal(select.options.length,1);assert.equal(select.options[0].value,'a');
state.pending=true;window.__itechInventoryRefresh();assert.equal(receive.disabled,true);assert.equal(add.disabled,true);
console.log('PASS inventory startup, receipt picker, archived exclusion and pending guard (synthetic DOM)');
