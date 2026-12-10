'use strict';

const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { createClient } = require('@supabase/supabase-js');

const url = process.env.API_URL;
assert.equal(new URL(url).origin, 'http://127.0.0.1:54321');
const client = () => createClient(url, process.env.ANON_KEY, {
  auth: { persistSession: false, autoRefreshToken: false }
});
function data(response) {
  if (response.error) throw new Error(response.error.code + ' ' + response.error.message);
  return response.data;
}

async function signedIn(number) {
  const session = client();
  data(await session.auth.signInWithPassword({
    email: 'qa' + number + '@example.test', password: 'Local-QA-only-2026!'
  }));
  return session;
}

async function observeRevision(reader, expectedRevision, mutate) {
  await reader.realtime.setAuth(data(await reader.auth.getSession()).session.access_token);
  let ready, observed;
  const subscribed = new Promise(resolve => { ready = resolve; });
  const changed = new Promise(resolve => { observed = resolve; });
  const channel = reader.channel('qa-revision-' + expectedRevision)
    .on('system', {}, message => {
      if (message.status === 'ok' && message.extension === 'postgres_changes') ready();
    })
    .on('postgres_changes', {event:'UPDATE', schema:'public', table:'itech_workspace', filter:'id=eq.main'}, event => {
      if (Number(event.new.revision) === expectedRevision) observed(event.new);
    });
  let timer;
  try {
    channel.subscribe();
    const deadline = new Promise((_, reject) => {
      timer = setTimeout(() => reject(Error('Realtime timeout waiting for revision ' + expectedRevision)), 45000);
    });
    await Promise.race([subscribed, deadline]);
    const result = data(await mutate());
    const event = await Promise.race([changed, deadline]);
    return { result, event };
  } finally {
    clearTimeout(timer);
    await reader.removeChannel(channel);
  }
}

async function checkArchiveAndRetirement(supervisor, reader, outsider, readWorkspace) {
  const before = await readWorkspace();
  const pr = before.dataset.printer.find(row => row.machine === 'QA-PR-001');
  const fixture = before.dataset.printer.find(row => row.machine === 'QA-RETIRE-AUTH');
  const archive = {
    p_operation: randomUUID(), p_printer: pr.recordId, p_expected: before.revision, p_archived: true
  };
  const setArchive = (account, params) => account.rpc('itech_printer_archive', params);
  assert.equal((await setArchive(reader, archive)).error?.code, '42501');
  assert.equal((await setArchive(outsider, archive)).error?.code, '42501');
  const archived = await observeRevision(reader, Number(before.revision)+1, () => setArchive(supervisor, archive));
  assert.equal(archived.event.dataset.printer.find(row => row.recordId === pr.recordId).archived, true);
  assert.deepEqual(archived.event.dataset.replacement, before.dataset.replacement);
  assert.deepEqual(data(await setArchive(supervisor, archive)), archived.result);
  const reading = {
    recordId:randomUUID(), equipment:pr.machine, risAtEvent:pr.ris, tech:'QA', remaining:'61',
    date:new Date().toISOString()
  };
  const readerId = data(await reader.auth.getUser()).user.id;
  const addReading = ws => reader.from('itech_workspace').update({
    dataset:{...ws.dataset, inspection:[...ws.dataset.inspection, reading]},
    revision:Number(ws.revision)+1, updated_by:readerId
  }).eq('id','main').eq('revision',ws.revision).select('revision').single();
  assert.equal((await addReading(await readWorkspace())).error?.code, '23514');
  const reactivate = {
    p_operation:randomUUID(), p_printer:pr.recordId, p_expected:archived.result.revision, p_archived:false
  };
  const active = await observeRevision(reader, Number(reactivate.p_expected)+1, () => setArchive(supervisor, reactivate));
  assert.equal(active.event.dataset.printer.find(row => row.recordId === pr.recordId).archived, false);
  data(await addReading(await readWorkspace()));

  const retire = {
    p_operation: randomUUID(), p_kind:'printer', p_id:fixture.recordId, p_reason:'QA cierre de simulación'
  };
  const retireRecord = (account, params) => account.rpc('itech_retire_test_record', params);
  const choices = data(await supervisor.rpc('itech_module_state')).testRecords;
  assert(choices.some(row => row.kind === retire.p_kind && row.recordId === fixture.recordId));
  assert.deepEqual(data(await reader.rpc('itech_module_state')).testRecords, []);
  assert.equal((await retireRecord(reader, retire)).error?.code, '42501');
  assert.equal((await retireRecord(outsider, retire)).error?.code, '42501');
  assert.equal((await retireRecord(supervisor, {...retire, p_id:pr.recordId})).error?.code, '42501');
  const enrolled = await readWorkspace();
  const retired = await observeRevision(reader, Number(enrolled.revision)+1, () => retireRecord(supervisor, retire));
  assert.equal(retired.result.effect, 'retired');
  const expected = {...enrolled.dataset, printer:enrolled.dataset.printer.filter(row => row.recordId !== fixture.recordId)};
  assert.deepEqual(retired.event.dataset, expected);
  assert.equal(data(await retireRecord(supervisor, retire)).duplicate, true);
  assert.deepEqual((await readWorkspace()).dataset, expected);
  assert(!data(await supervisor.rpc('itech_module_state')).testRecords.some(row => row.recordId === fixture.recordId));
  console.log('PASS Supabase Auth/PostgREST and Realtime: supervisor archive/reactivation, read-only restrictions, archived inspection rejected, exact test-record retirement, preserved records and idempotent retry.');
}

async function run() {
  const [supervisor, reader, outsider] = await Promise.all([0, 1, 2].map(signedIn));
  try {
    // PostgREST reloads its schema cache asynchronously after DDL.
    let response;
    for (let i = 0; i < 25; i++) {
      response = await supervisor.rpc('itech_module_state');
      if (response.error?.code !== 'PGRST202') break;
      await delay(200);
    }
    assert.equal(data(response).canManage, true);
    assert.equal(data(await reader.rpc('itech_module_state')).canManage, false);
    assert.equal((await outsider.rpc('itech_module_state')).error?.code, '42501');
    assert((await client().rpc('itech_module_state')).error);

    const readWorkspace = async () =>
      data(await reader.from('itech_workspace').select('dataset,revision').eq('id','main').single());
    const beforeLink = await readWorkspace();
    const part = 'QA-SERIAL-RPC';
    const stock = beforeLink.dataset.inventory.find(item => item.part === part).recordId;
    const historical = beforeLink.dataset.replacement.find(item => item.stockPart === part);
    assert(historical?.inventoryOperationId, 'Missing replacement from the prior release');
    const link = {
      p_cycle: historical.recordId, p_serial: 'QA-PHYSICAL-1001', p_installed_at: '2025-12-01T12:00:00Z'
    };
    assert.equal((await reader.rpc('itech_module_link', link)).error?.code, '42501');
    const {result:linked, event} = await observeRevision(reader, Number(beforeLink.revision)+1,
      () => supervisor.rpc('itech_module_link', link));
    assert(event.dataset.replacement.some(record => record.recordId === link.p_cycle));
    const retry = data(await supervisor.rpc('itech_module_link', link));
    assert.equal(retry.duplicate, true);
    assert.equal(retry.moduleId, linked.moduleId);
    const afterLink = await readWorkspace();
    assert.deepEqual(afterLink.dataset, beforeLink.dataset);
    assert.equal(Number(afterLink.revision), Number(beforeLink.revision) + 1);
    const priorCycle = data(await reader.rpc('itech_module_state')).cycles.find(row => row.cycleId === link.p_cycle);
    assert.equal(priorCycle.moduleId, linked.moduleId);
    assert.equal(priorCycle.serial, link.p_serial);
    assert.equal(priorCycle.status, 'installed');
    assert.equal(priorCycle.risAtEvent, historical.risAtEvent);
    data(await supervisor.rpc('itech_module_end', {
      p_cycle: link.p_cycle, p_ended_at: '2025-12-02T12:00:00Z'
    }));
    const request = {
      p_operation: randomUUID(), p_serial: 'QA-PHYSICAL-1001',
      p_installed_at: '2026-01-02T12:00:00Z', p_previous_cycle: null,
      p_request: { action: 'replacement', recordId: stock, reason: 'QA instalación',
        replacement: { equipment: 'QA-PR-001', old: 'QA anterior', new: 'QA entrante', tech: 'QA', installedOn: '2026-01-02' } }
    };
    assert.equal((await reader.rpc('itech_module_replace', request)).error?.code, '42501');
    const replacement = data(await supervisor.rpc('itech_module_replace', request));
    assert.equal(replacement.moduleId, linked.moduleId);
    assert.notEqual(replacement.replacementId, link.p_cycle);
    data(await supervisor.rpc('itech_module_replace', request));

    async function snapshot() {
      const ws = data(await reader.from('itech_workspace').select('dataset,revision').eq('id','main').single());
      const state = data(await reader.rpc('itech_module_state'));
      const cycle = state.cycles.find(row => row.cycleId === replacement.replacementId);
      const earlier = state.cycles.find(row => row.cycleId === link.p_cycle);
      assert.equal(earlier.status, 'ended');
      assert.equal(earlier.moduleId, linked.moduleId);
      assert(cycle, 'The persisted module must be visible to another active member');
      assert(ws.dataset.replacement.some(row => row.recordId === cycle.cycleId));
      const quantity = Number(ws.dataset.inventory.find(row => row.recordId === stock).quantity);
      assert.equal(Number(state.revision), Number(ws.revision));
      return { cycle, quantity, ws };
    }
    const installed = await snapshot();
    assert.equal(installed.cycle.status, 'installed');
    assert.equal(installed.quantity, 1);
    const reading = {
      recordId: randomUUID(), equipment: installed.cycle.printer, risAtEvent: installed.cycle.risAtEvent,
      moduleCycleId: installed.cycle.cycleId, moduleId: installed.cycle.moduleId, moduleSerial: installed.cycle.serial,
      remaining: '72', tech: 'QA', date: '2026-01-02T14:00:00Z'
    };
    const observed = installed.ws.dataset;
    observed.inspection.push(reading);
    data(await reader.from('itech_workspace').update({
      dataset: observed, revision: Number(installed.ws.revision) + 1,
      updated_by: data(await reader.auth.getUser()).user.id
    }).eq('id','main').eq('revision', installed.ws.revision).select('revision').single());
    const cancel = {
      p_id: installed.cycle.cycleId, p_operation: randomUUID(), p_kind: 'physical_return',
      p_reason: 'QA devolución verificada', p_reference: 'QA-RETURN-SERIAL'
    };
    assert.equal((await reader.rpc('itech_module_cancel', cancel)).error?.code, '42501');
    const replies = await Promise.all([1,2].map(() => supervisor.rpc('itech_module_cancel', cancel)));
    replies.forEach(data);
    const final = await snapshot();
    assert.equal(final.cycle.status, 'voided');
    assert.equal(final.quantity, 2);
    assert.deepEqual(final.ws.dataset.inspection.find(row => row.recordId === reading.recordId), reading);
    const history = data(await reader.rpc('itech_inventory_history', {p_stock_id: stock})).rows;
    assert.equal(history.filter(row => row.kind === 'replacement').length, 2);
    assert.equal(history.filter(row => row.kind === 'reverse').length, 1);
    await checkArchiveAndRetirement(supervisor, reader, outsider, readWorkspace);
    console.log('PASS local Supabase Auth + PostgREST: supervisor, read-only member, outsider, authenticated historical link, Realtime revision and retry, same-serial reinstall, concurrent cancellation, preserved history and stock 2 → 1 → 2');
  } finally {
    await Promise.all([supervisor, reader, outsider].map(c => c.auth.signOut()));
  }
}

run().catch(error => { console.error(error); process.exitCode = 1; });
