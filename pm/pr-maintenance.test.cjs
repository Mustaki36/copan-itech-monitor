const a=require('node:assert/strict'),m=require('./pr-maintenance.cjs');const s={ris:[{code:'QA-1'}],pr:[{ris:'QA-1',code:'PR-0001'}],installed:[{ris:'QA-1',pr:'PR-0001',sp:'QA-SP'}]};const p={ris:'QA-1',pr:'PR-0001',id:'P1',revision:'1',status:'APPROVED',tasks:[{id:'T1',description:'Inspect',sp:'QA-SP'}]};a.throws(()=>m.plan(s,{...p,pr:null}),/PR only/);a.throws(()=>m.plan(s,{...p,sp:'QA-SP'}),/PR only/);a.throws(()=>m.plan(s,{...p,tasks:[{id:'T1',description:'Inspect',sp:'MISSING'}]}),/not installed/);const o=m.schedule(s,p,'2026-12-18');a.throws(()=>m.schedule(s,p,o.due,[o]),/Duplicate/);a.throws(()=>m.close({...o,status:'IN_PROGRESS'},[],{reviewer:'QA',date:o.due}),/Incomplete/);const c=m.close({...o,status:'IN_PROGRESS'},[{id:'T1',result:'PASS',evidence:'QA-E'}],{reviewer:'QA',date:o.due});a.equal(m.summary([c],'QA-1','2026-12-01','2026-12-31').compliance,100);a.equal(m.summary([],'QA-1','2026-12-01','2026-12-31').compliance,null);console.log('PASS PR-only PM');
// The maintenance order keeps the RIS/PR pair documented when scheduled.
const moved={...s,ris:[...s.ris,{code:'QA-2'}],pr:s.pr.map(pr=>({...pr,ris:'QA-2'})),
 installed:s.installed.map(part=>({...part,ris:'QA-2'}))};
const next=m.schedule(moved,{...p,ris:'QA-2'},'2026-12-21');
const both=[c,next];
a.deepEqual(m.summary(both,'QA-1','2026-12-01','2026-12-31').rows.map(x=>[x.pr,x.ris]),[['PR-0001','QA-1']]);
a.deepEqual(m.summary(both,'QA-2','2026-12-01','2026-12-31').rows.map(x=>[x.pr,x.ris]),[['PR-0001','QA-2']]);
console.log('PASS maintenance history retains the documented RIS after an asset transfer');
