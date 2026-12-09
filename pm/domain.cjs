'use strict';
const assertText=(v,n)=>{if(typeof v!=='string'||!v.trim())throw Error(n+' required');return v.trim()};
function asset(input,existing=[]){const id=assertText(input.id,'id'),ris=assertText(input.ris,'RIS'),area=assertText(input.area,'area');if(existing.some(x=>x.id===id||x.ris.toUpperCase()===ris.toUpperCase()))throw Error('Duplicate asset');if(input.parentId&&!existing.some(x=>x.id===input.parentId))throw Error('Unknown parent');return Object.freeze({id,ris,area,parentId:input.parentId||null,name:assertText(input.name,'name'),criticality:'UNASSESSED'});}
function date(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v))throw Error('Invalid date');const d=new Date(v+'T00:00:00Z');if(!Number.isFinite(+d)||d.toISOString().slice(0,10)!==v)throw Error('Invalid date');return d}
function dueAfterDays(v,days){const d=date(v);if(!Number.isSafeInteger(days)||days<1||days>3650)throw Error('Invalid interval');d.setUTCDate(d.getUTCDate()+days);return d.toISOString().slice(0,10)}
module.exports={asset,dueAfterDays};
