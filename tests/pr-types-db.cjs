// Exercise the v024 upgrade and its public RPCs against the populated v023 fixture.
const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {execFileSync} = require('node:child_process');
const {sql,json,quote,supervisor,technician} = require('./ris-pr-catalog-db.cjs');

const state = (user=supervisor) => json(user,'select public.itech_catalog_state()');
const dataset = () => json(null,"select dataset from public.itech_workspace where id='main'");
const call = (user, revision, request, operation=randomUUID()) =>
  json(user,'select public.itech_catalog_apply('+quote(operation)+','+Number(revision)+','+quote(JSON.stringify(request))+'::jsonb)');
const mutate = async (user, request) => call(user,(await state(user)).revision,request);
const open = (s,id) => s.assignments.filter(item=>item.printerId===id && !item.endedAt);

async function run() {
  assert.equal(process.env.PGDATABASE,'module_release_qa');
  assert(['localhost','127.0.0.1','::1'].includes(process.env.PGHOST));
  assert.equal(await sql(null,'select current_database()'),'module_release_qa');
  const before=await dataset(), old=await state();
  // Before first use, recovery must restore the previous public contract and data.
  const migration=file=>execFileSync('psql',['-1Xq','-v','ON_ERROR_STOP=1','-f',file],{stdio:'pipe'});
  migration('db/pr-types-v024.sql');
  migration('db/pr-types-v024-rollback.sql');
  assert.deepEqual(await state(),old);
  assert.deepEqual(await dataset(),before);
  migration('db/pr-types-v024.sql');
  const first=await state();
  // Backend classification must preserve every legacy field and interval.
  const after=await dataset();
  for (const key of Object.keys(before)) {
    if(key!=='printer') assert.deepEqual(after[key],before[key]);
  }
  assert.equal(after.printer.length,before.printer.length);
  for(const row of before.printer) {
    const upgraded=after.printer.find(pr=>pr.recordId===row.recordId);
    assert(upgraded);
    for(const key of Object.keys(row)) assert.deepEqual(upgraded[key],row[key]);
  }
  assert.deepEqual(first.assignments.map(({prId,...legacy})=>{
    assert.equal(prId,legacy.printerId);
    return legacy;
  }),old.assignments);
  const printer=first.prTypes.find(type=>type.isPrinter);
  assert(printer);
  await assert.rejects(mutate(supervisor,{action:'pr_type_archive',id:printer.recordId,archived:true}),/23514/);
  await assert.rejects(mutate(supervisor,{action:'pr_type_edit',id:printer.recordId,label:'Renombrado'}),/23514/);
  assert.equal(await sql(null,"select has_table_privilege('authenticated','itech_private.pr_types','UPDATE') or has_table_privilege('anon','itech_private.pr_types','SELECT')"),'f');
  assert.deepEqual(first.printers.map(pr=>pr.recordId).sort(),old.printers.map(pr=>pr.recordId).sort());
  assert(first.prs.every(pr=>pr.typeId===printer.recordId && pr.isPrinter===true));
  await assert.rejects(state('anon'),/42501/);
  const typeRequest={action:'pr_type_create',label:'Mecánico QA'};
  await assert.rejects(mutate(technician,typeRequest),/42501/);
  const op=randomUUID(), rev=first.revision;
  const competing=await Promise.allSettled([call(supervisor,rev,typeRequest,op),
    call(supervisor,rev,{action:'pr_type_create',label:'Alterno QA'})]);
  assert.equal(competing.filter(result=>result.status==='fulfilled').length,1);
  assert.match(competing.find(result=>result.status==='rejected').reason.message,/40001/);
  const won=competing[0].status==='fulfilled';
  const currentRevision=won?rev:(await state()).revision;
  const typeId=(won?competing[0].value:await call(supervisor,currentRevision,typeRequest,op)).id;
  const replay=await call(supervisor,currentRevision,typeRequest,op);
  assert.equal(replay.duplicate,true);
  assert.equal(replay.id,typeId);
  await assert.rejects(call(supervisor,currentRevision,{...typeRequest,label:'Cambio QA'},op),/23505/);
  await mutate(supervisor,{action:'pr_type_edit',id:typeId,label:'Mecánica QA'});
  const latest=await state();
  assert(latest.prTypes.some(t=>t.recordId===typeId && t.label==='Mecánica QA' && !t.isPrinter));
  const ris=latest.ris.find(item=>item.code==='128').recordId;
  const dest=latest.ris.find(item=>item.code==='973').recordId;
  const installed=latest.prs.find(item=>item.machine==='PR-872300');
  assert(installed);
  await assert.rejects(mutate(supervisor,{action:'pr_edit',id:installed.recordId,typeId,model:installed.model}),/23514/);
  await assert.rejects(mutate(supervisor,{action:'pr_create',code:'PR-304',typeId:randomUUID()}));
  const id=(await mutate(supervisor,{action:'pr_create',code:'PR-304',typeId})).id;
  const other=(await mutate(supervisor,{action:'pr_create',code:'PR-305',typeId:printer.recordId,model:'QA'})).id;
  for (const pr of [id,other]) await mutate(technician,{action:'assign',id:pr,risId:ris});
  let checked=await state(technician);
  assert.equal(open(checked,id)[0].ris,'128');
  assert.equal(open(checked,other)[0].ris,'128');
  assert(!checked.printers.some(pr=>pr.recordId===id));
  assert(checked.printers.some(pr=>pr.recordId===other));
  assert(checked.prs.some(pr=>pr.recordId===id && pr.typeId===typeId && !pr.isPrinter));
  const addReading=`update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',
    dataset->'inspection'||jsonb_build_array(jsonb_build_object('recordId',gen_random_uuid(),'equipment','PR-304',
      'risAtEvent','128','date',clock_timestamp(),'remaining','70'))),revision=revision+1 where id='main'`;
  await assert.rejects(sql(technician,addReading),/23514.*printer/i);
  await assert.rejects(mutate(supervisor,{action:'pr_type_archive',id:typeId,archived:true}));
  await mutate(technician,{action:'assign',id,risId:dest});
  const changed=await state();
  assert.equal(changed.assignments.filter(item=>item.printerId===id).length,2);
  assert.equal(open(changed,id).length,1);
  assert.equal(open(changed,id)[0].fromRis,'128');
  assert.equal(open(changed,other)[0].ris,'128');
  await mutate(supervisor,{action:'pr_edit',id,typeId:printer.recordId,model:'Equipo reclasificado'});
  checked=await state();
  assert(checked.printers.some(pr=>pr.recordId===id && pr.ris==='973'));
  assert.deepEqual(checked.assignments,changed.assignments);
  await mutate(supervisor,{action:'pr_type_archive',id:typeId,archived:true});
  await assert.rejects(mutate(supervisor,{action:'pr_create',code:'PR-306',typeId}));
  await mutate(supervisor,{action:'pr_type_archive',id:typeId,archived:false});
  await mutate(supervisor,{action:'pr_edit',id,typeId,model:''});
  const persisted=await state(technician);
  assert(persisted.prs.some(pr=>pr.recordId===id && pr.typeId===typeId && pr.ris==='973'));
  assert(!persisted.printers.some(pr=>pr.recordId===id));
  for(const key of ['inventory','inspection','replacement']) assert.deepEqual((await dataset())[key],before[key]);
  assert.throws(()=>migration('db/pr-types-v024-rollback.sql'),/Actividad posterior/);
  assert.deepEqual(await state(technician),persisted);
  console.log('PASS AUD-PR-001 migration preservation, role restrictions, concurrent type revisions, idempotent replay, type administration, two PR on one RIS, permanent UUID, transfers and persisted printer filtering');
}
run().catch(error=>{console.error(error);process.exitCode=1;});
