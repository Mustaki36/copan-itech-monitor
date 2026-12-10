// Run only on the synthetic database initialized by tests/module-rpc-db.sql.
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const exec = promisify(execFile);
const admin = null;
const supervisor = '11111111-1111-4111-8111-111111111111';
const technician = '22222222-2222-4222-8222-222222222222';
const inactive = '33333333-3333-4333-8333-333333333333';
const warehouse = '44444444-4444-4444-8444-444444444444';

const quote = value => "'" + String(value).replaceAll("'", "''") + "'";
async function sql(user, query) {
  const session = user ? 'set role ' + (user === 'anon' ? 'anon;' :
    "authenticated; set request.jwt.claim.sub=" + quote(user) + ';') : '';
  const result = await exec('psql', ['-XAtq','-v','ON_ERROR_STOP=1','-v','VERBOSITY=verbose','-c',session + query]);
  return result.stdout.trim();
}
const json = async (user, query) => JSON.parse(await sql(user, query));
const state = (user=technician) => json(user, 'select public.itech_catalog_state()');
const snapshot = () => json(admin, "select dataset from public.itech_workspace where id='main'");
function apply(user, revision, request, operation = randomUUID()) {
  return json(user, 'select public.itech_catalog_apply(' +
    [quote(operation), Number(revision), quote(JSON.stringify(request)) + '::jsonb'].join(',') + ')');
}
async function run() {
  assert.equal(process.env.PGDATABASE, 'module_release_qa');
  assert(['localhost','127.0.0.1','::1'].includes(process.env.PGHOST));
  assert.equal(await sql(admin, 'select current_database()'), 'module_release_qa');
  await sql(admin, "update public.itech_members set role='technician' where user_id=" + quote(technician) +
    ";insert into public.itech_members(user_id,display_name,role,active) values(" + quote(warehouse) + ",'QA warehouse','warehouse',true)");
  // Two explicit dated transfers and a mixed history with no reliable installation date.
  const legacy = (machine,history) => ({machine,ris:'973',history});
  const change = (machine,ris,changedAt,reason='Reasignación RIS') => ({previous:{machine,ris},reason,changedAt});
  const legacyRows = [
    legacy('PR-971',[change('PR-971','971','2020-01-01T09:00:00Z'),change('PR-971','972','2020-03-01T09:00:00Z')]),
    legacy('PR-972',[change('PR-972','971','2020-01-01T09:00:00Z','Cambio de modelo')])
  ];
  await sql(supervisor, "update public.itech_workspace set dataset=jsonb_set(dataset,'{printer}',dataset->'printer'||"+
    quote(JSON.stringify(legacyRows))+"::jsonb),revision=revision+1 where id='main'");
  const before = await snapshot();
  await exec('psql',['-Xq','-v','ON_ERROR_STOP=1','-f','db/ris-pr-release.sql']);
  assert.deepEqual(await snapshot(), before);
  const first = await state();
  assert.deepEqual(first.printers.map(p=>p.recordId).sort(), before.printer.map(p=>p.recordId).sort());
  for (const printer of before.printer.filter(p=>p.ris)) {
    const assignments=first.assignments.filter(a=>a.printerId===printer.recordId);
    if(printer.machine==='PR-971'){
      assert.equal(assignments.length,3);
      const ordered=assignments.sort((a,b)=>a.ris.localeCompare(b.ris));
      assert.deepEqual(ordered.map(a=>a.ris),['971','972','973']);
      assert.deepEqual(ordered.map(a=>a.source),['legacy_observed','legacy_transfer','legacy_transfer']);
      assert.equal(ordered[0].startedAt,null);
      assert.equal(ordered[0].endedAt,ordered[1].startedAt);
      assert.equal(ordered[1].endedAt,ordered[2].startedAt);
      assert.equal(Date.parse(ordered[2].startedAt),Date.parse('2020-03-01T09:00:00Z'));
      continue;
    }
    assert.equal(assignments.length,1);
    assert.equal(assignments[0].ris,printer.ris);
    assert.equal(assignments[0].startedAt,null);
    assert.equal(assignments[0].source,'legacy_observed');
  }
  console.log('PASS migration preserves complete workspace, permanent UUIDs and unknown historical times');
  await assert.rejects(state('anon'), /42501/);
  await assert.rejects(state(inactive), /42501/);
  assert.equal((await state(warehouse)).canAssign,false);
  assert.equal((await state(technician)).canAssign,true);
  assert.equal((await state(technician)).canManage,false);
  assert.equal((await state(supervisor)).canManage,true);
  const createPR={action:'pr_create',code:'PR-300',model:'QA-A',serial:'QA-300'};
  await assert.rejects(apply(technician,first.revision,createPR),/42501/);
  const mutate=async (user,request)=>apply(user,(await state(user)).revision,request);
  const p=(await mutate(supervisor,createPR)).id;
  assert(p);
  await assert.rejects(mutate(supervisor,{...createPR,code:'pr-300'}), /23505/);
  const a=(await mutate(supervisor,{action:'ris_create',code:'128',label:'QA origen'})).id;
  const b=(await mutate(supervisor,{action:'ris_create',code:'129',label:'QA destino'})).id;
  const c=(await mutate(supervisor,{action:'ris_create',code:'130',label:'QA alterno'})).id;
  await assert.rejects(mutate(supervisor,{action:'ris_create',code:'128',label:'Otro'}), /23505/);
  await mutate(supervisor,{action:'ris_edit',id:b,label:'QA verificado'});
  await mutate(supervisor,{action:'pr_edit',id:p,model:'QA-B',serial:'QA-300'});
  const edited=await state();
  const editedPr=edited.printers.find(x=>x.recordId===p);
  assert.equal(editedPr.model,'QA-B');
  assert.equal(editedPr.history.at(-1).previous.model,'QA-A');
  assert.equal(edited.ris.find(r=>r.recordId===b).history.at(-1).previous.label,'QA destino');
  const to=risId=>({action:'assign',id:p,risId});
  await assert.rejects(mutate(warehouse,to(a)),/42501/);
  await mutate(technician,to(a));
  const reading={recordId:randomUUID(),equipment:'PR-300',remaining:'79',date:new Date().toISOString(),tech:'QA',risAtEvent:'128'};
  await sql(technician, "update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',dataset->'inspection'||" +
    quote(JSON.stringify([reading]))+"::jsonb),revision=revision+1 where id='main'");
  const atOrigin=await snapshot();
  console.log('PASS roles, canonical duplicates, independent catalog creation, authorized edits and initial assignment');
  const expected=(await state()).revision;
  const operations=[randomUUID(),randomUUID()];
  const requests=[to(b),to(c)];
  const result=await Promise.allSettled(requests.map((req,i)=>apply(technician,expected,req,operations[i])));
  assert.equal(result.filter(r=>r.status==='fulfilled').length,1);
  assert.match(result.find(r=>r.status==='rejected').reason.message,/40001/);
  const winner=result.findIndex(r=>r.status==='fulfilled');
  const confirmed=result[winner].value;
  const repeated=await Promise.all([0,1].map(()=>apply(technician,expected,requests[winner],operations[winner])));
  for (const replay of repeated) {
    assert.equal(replay.revision,confirmed.revision);
    assert.equal(replay.operationId,operations[winner]);
  }
  await assert.rejects(apply(technician,expected,requests[1-winner],operations[winner]),/23505/);
  const actual=await state(supervisor);
  const dest=['129','130'][winner];
  const printer=actual.printers.filter(pr=>pr.machine==='PR-300');
  assert.equal(printer.length,1);
  assert.equal(printer[0].recordId,p);
  assert.equal(printer[0].ris,dest);
  const history=actual.assignments.filter(row=>row.printerId===p);
  assert.equal(history.length,2);
  const prior=history.find(row=>row.ris==='128');
  const next=history.find(row=>row.ris===dest);
  assert(prior.startedAt && prior.endedAt && next.startedAt);
  assert.equal(prior.endedAt,next.startedAt);
  assert.equal(next.endedAt,null);
  assert.equal(next.actor,technician);
  assert.equal(next.fromRis,'128');
  assert.equal(next.operationId,operations[winner]);
  assert.equal(actual.revision,Number(expected)+1);
  const after=await snapshot();
  for (const field of ['inspection','inventory','replacement']) assert.deepEqual(after[field],atOrigin[field]);
  assert.equal(after.inspection.find(r=>r.recordId===reading.recordId).risAtEvent,'128');
  console.log('PASS simultaneous conflicting transfers, two independent SQL connections, two equal retries, committed reread, original RIS, one PR and one active assignment');
  await assert.rejects(mutate(supervisor,{action:'ris_archive',id:[b,c][winner],archived:true}));
  await mutate(supervisor,{action:'ris_archive',id:[b,c][1-winner],archived:true});
  const stable=await state();
  await assert.rejects(mutate(technician,requests[1-winner]));
  assert.deepEqual(await state(),stable);
  console.log('PASS invalid destination rolled back; archive retained the RIS and history');
}
module.exports = {sql, json, quote, supervisor, technician};
if (require.main === module) run().catch(error=>{console.error(error);process.exitCode=1;});
