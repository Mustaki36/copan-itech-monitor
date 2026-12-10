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

    const stock = data(await supervisor.rpc('itech_inventory_apply', {
      p_operation_id: randomUUID(),
      p_request: { action: 'new', part: 'QA-SERIAL-RPC', location: 'QA bench', quantity: 2, reason: 'QA apertura' }
    })).balances[0].stockId;
    const request = {
      p_operation: randomUUID(), p_serial: 'QA-PHYSICAL-1001',
      p_installed_at: '2026-01-02T12:00:00Z', p_previous_cycle: null,
      p_request: { action: 'replacement', recordId: stock, reason: 'QA instalación',
        replacement: { equipment: 'QA-PR-001', old: 'QA anterior', new: 'QA entrante', tech: 'QA', installedOn: '2026-01-02' } }
    };
    assert.equal((await reader.rpc('itech_module_replace', request)).error?.code, '42501');
    data(await supervisor.rpc('itech_module_replace', request));
    data(await supervisor.rpc('itech_module_replace', request));

    async function snapshot() {
      const ws = data(await reader.from('itech_workspace').select('dataset,revision').eq('id','main').single());
      const state = data(await reader.rpc('itech_module_state'));
      const cycle = state.cycles.find(row => row.serial === request.p_serial);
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
    assert.equal(history.filter(row => row.kind === 'replacement').length, 1);
    assert.equal(history.filter(row => row.kind === 'reverse').length, 1);
    console.log('PASS local Supabase Auth + PostgREST: supervisor, read-only member, outsider, serialized install, concurrent cancellation, preserved history and stock 2 → 1 → 2');
  } finally {
    await Promise.all([supervisor, reader, outsider].map(c => c.auth.signOut()));
  }
}

run().catch(error => { console.error(error); process.exitCode = 1; });
