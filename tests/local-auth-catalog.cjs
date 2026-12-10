const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {setTimeout: delay} = require('node:timers/promises');
const {createClient} = require('@supabase/supabase-js');
const {observeRevision} = require('./local-auth-observe.cjs');

const url=process.env.API_URL;
assert.equal(new URL(url).origin,'http://127.0.0.1:54321');
const client=()=>createClient(url,process.env.ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
function ok(response) {
  if (response.error) throw new Error(response.error.code+' '+response.error.message);
  return response.data;
}
async function signIn(number) {
  const account=client();
  ok(await account.auth.signInWithPassword({email:'qa'+number+'@example.test',password:'Local-QA-only-2026!'}));
  return account;
}
async function run() {
  const [manager,technician,outsider]=await Promise.all([0,1,2].map(signIn));
  try {
    let first;
    for (let i=0;i<30;i++) {
      first=await manager.rpc('itech_catalog_state');
      if(first.error?.code!=='PGRST202') break;
      await delay(200);
    }
    assert.equal(ok(first).canManage,true);
    assert.equal(ok(await technician.rpc('itech_catalog_state')).canManage,false);
    assert((await client().rpc('itech_catalog_state')).error);
    assert.equal((await outsider.rpc('itech_catalog_state')).error?.code,'42501');
    const create={action:'pr_create',code:'PR-300',model:'QA',serial:'QA-LOCAL-300'};
    const call=(account,expected,request,operation=randomUUID())=>account.rpc('itech_catalog_apply',
      {p_operation:operation,p_expected:expected,p_request:request});
    const revision=async()=>ok(await technician.rpc('itech_catalog_state')).revision;
    assert.equal((await call(technician,await revision(),create)).error?.code,'42501');
    const printer=ok(await call(manager,await revision(),create)).id;
    const origin=ok(await call(manager,await revision(),{action:'ris_create',code:'128',label:'QA origen'})).id;
    const dest=ok(await call(manager,await revision(),{action:'ris_create',code:'129',label:'QA destino'})).id;
    ok(await call(technician,await revision(),{action:'assign',id:printer,risId:origin}));
    const equipmentType=ok(first).prTypes.find(type=>!type.isPrinter&&!type.archived);
    assert(equipmentType);
    const equipment=ok(await call(manager,await revision(),{action:'pr_create',code:'PR-302',typeId:equipmentType.recordId})).id;
    ok(await call(technician,await revision(),{action:'assign',id:equipment,risId:origin}));
    const sameRis=ok(await manager.rpc('itech_catalog_state'));
    assert(sameRis.prs.some(pr=>pr.recordId===equipment&&pr.ris==='128'));
    assert(sameRis.prs.some(pr=>pr.recordId===printer&&pr.ris==='128'));
    assert(!sameRis.printers.some(pr=>pr.recordId===equipment));
    const request={action:'assign',id:printer,risId:dest};
    const operation=randomUUID();
    const expected=await revision();
    const {result,event}=await observeRevision(manager,Number(expected)+1,()=>call(technician,expected,request,operation));
    assert.equal(event.dataset.printer.find(p=>p.recordId===printer).ris,'129');
    assert.equal(result.operationId,operation);
    const retry=ok(await call(technician,expected,request,operation));
    assert.equal(retry.revision,result.revision);
    await technician.auth.signOut();
    const reopened=await signIn(1);
    try {
      const latest=ok(await reopened.rpc('itech_catalog_state'));
      assert(latest.prs.some(pr=>pr.recordId===equipment&&pr.ris==='128'));
      assert(!latest.printers.some(pr=>pr.recordId===equipment));
      const history=latest.assignments.filter(a=>a.printerId===printer);
      assert.equal(history.length,2);
      assert.equal(history.filter(a=>!a.endedAt).length,1);
      assert.equal(history.find(a=>!a.endedAt).fromRis,'128');
      assert.equal(latest.printers.filter(p=>p.machine==='PR-300').length,1);
      assert.deepEqual(latest, {...ok(await manager.rpc('itech_catalog_state')),canManage:false,canAssign:true});
    } finally {await reopened.auth.signOut();}
    console.log('PASS real local Supabase Auth, PostgREST, two accounts, Realtime transfer delivery, duplicate request, fresh login and persisted assignment history');
  } finally {await Promise.all([manager,technician,outsider].map(a=>a.auth.signOut()));}
}
run().catch(e=>{console.error(e);process.exitCode=1;});
