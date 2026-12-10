const { chromium } = require('playwright');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const origin = 'http://localhost';
const printer = 'QA-PR-017';
const ris = 'QA-RIS-117';
const part = 'QA-SP-200';
const stockId = '10000000-0000-4000-8000-000000000001';
const owner = '10000000-0000-4000-8000-000000000002';
const historicalId = '10000000-0000-4000-8000-000000000003';
const serial = 'QA-SERIAL-1301';
const day = '2026-01-03';

// Only the SDK transport is substituted. Navigation, forms, session setup,
// journals, state refresh, DOM rendering and validation run as shipped.
const sdk = `
export function createClient() {
  return {
    auth: {
      onAuthStateChange() {},
      async getSession() { return {data: {session: {user: {id: '${owner}'}}}} }
    },
    from(table) {
      let update;
      const read = () => update ? window.qaSaveWorkspace(update) : window.qaReadTable(table);
      return {
        update(value) { update = value; return this }, select() { return this }, eq() { return this }, order() { return this },
        maybeSingle: read, single: read, then(resolve, reject) { return read().then(resolve, reject) }
      };
    },
    rpc(name, params) { return window.qaRpc(name, params) },
    channel() { return { on() {return this}, subscribe() {return this} } },
    async removeChannel() {}
  };
}`;

async function attachFixture(page, fixture) {
  const account = fixture.owner || owner;
  await page.exposeFunction('qaReadTable', table => {
    if (fixture.readTable) return fixture.readTable(table);
    if (table === 'itech_workspace') {
      return {data: {dataset: fixture.workspace, revision: fixture.revision}};
    }
    if (table === 'itech_members') {
      return {data: {user_id: owner, active: true, role: 'technician', display_name: 'QA'}};
    }
    if (['itech_storage_locations', 'itech_categories'].includes(table)) return {data: []};
    throw Error('Unexpected table ' + table);
  });
  await page.exposeFunction('qaSaveWorkspace', update => {
    if (fixture.saveWorkspace) return fixture.saveWorkspace(update);
    assert.equal(update.revision, fixture.revision + 1);
    fixture.workspace = update.dataset;
    fixture.revision = update.revision;
    return {data: {revision: fixture.revision}};
  });
  await page.exposeFunction('qaRpc', (name, params) => fixture.rpc(name, params));
  await page.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.hostname === 'cdn.jsdelivr.net' && url.pathname.endsWith('/+esm') &&
        url.pathname.includes('@supabase/supabase-js@')) {
      return route.fulfill({body: sdk.replace(owner,account), contentType: 'text/javascript', headers: {'Access-Control-Allow-Origin': '*'}});
    }
    if (url.origin !== origin) return route.abort();
    const file = path.resolve(root, '.' + (url.pathname === '/' ? '/index.html' : url.pathname));
    if (!file.startsWith(root + path.sep)) return route.abort();
    try {
      const contentType = {'.html':'text/html', '.js':'text/javascript', '.png':'image/png', '.json':'application/json', '.webmanifest':'application/manifest+json'}[path.extname(file)];
      await route.fulfill({body: await fs.readFile(file), contentType});
    } catch {
      await route.fulfill({status: 404});
    }
  });
}

function createFixture() {
  const history = {
    recordId: historicalId, equipment: printer, risAtEvent: ris, installedOn: '2026-01-01',
    stockPart: part, old: 'anterior', new: 'histórico', tech: 'QA',
    date: '2026-01-01T13:00:00Z', updatedAt: '2026-01-01T14:00:00Z',
    inventoryOperationId: randomUUID()
  };
  return {
    workspace: {
      printer: [{recordId: randomUUID(), machine: printer, ris, model: 'Domino A', serial: 'QA-PR-SN'}],
      inventory: [{recordId: stockId, part, quantity: 8, location: 'QA', locationDetail: '1'}],
      inspection: [], replacement: [history]
    },
    canManage: true, revision: 1, calls: [], testRecords: [{kind:'inventory',recordId:stockId}],
    cycles: [{cycleId: historicalId, moduleId: null, serial: null, part, printer, risAtEvent: ris, installedAt: null, endedAt: null, status: 'unverified', cancellation: null}],
    rpc(name, params) {
      if (name === 'itech_catalog_state') {
        const printerType={recordId:'00000000-0000-4000-8000-000000000001',label:'Printer',isPrinter:true,archived:false};
        const printers=this.workspace.printer.map(pr=>({...pr,typeId:printerType.recordId,typeLabel:printerType.label,isPrinter:true}));
        return {data:{revision:this.revision,canManage:this.canManage,canAssign:true,ris:[],prTypes:[printerType],prs:printers,printers,assignments:[]}};
      }
      if (name === 'itech_module_state') return {data: {revision: this.revision, canManage: this.canManage, cycles: this.cycles, testRecords: this.canManage?this.testRecords:[]}};
      if (name === 'itech_retire_test_record') {
        assert(this.canManage);
        assert.equal(params.p_kind,'inventory');
        assert.equal(params.p_id,stockId);
        assert.equal(params.p_reason,'QA del manifiesto');
        assert.equal(this.testRecords.length,1);
        this.testRecords=[];
        Object.assign(this.workspace.inventory[0],{quantity:'0',archived:true});
        return {data:{operationId:params.p_operation,recordId:stockId,kind:'inventory',
          effect:'archived_stock',revision:++this.revision,duplicate:false}};
      }
      if (name === 'itech_printer_archive') {
        assert(this.canManage);
        assert.equal(params.p_expected,this.revision);
        const row=this.workspace.printer.find(pr => pr.recordId===params.p_printer);
        assert(row);
        row.archived=params.p_archived;
        return {data:{operationId:params.p_operation,printerId:row.recordId,archived:row.archived,revision:++this.revision}};
      }
      if (name === 'itech_inventory_history') return {data: {rows: []}};
      this.calls.push({name, params});
      const p = params;
      if (name === 'itech_module_link') {
        const row = this.cycles.find(c => c.cycleId === p.p_cycle);
        Object.assign(row, {moduleId: randomUUID(), serial: p.p_serial, installedAt: p.p_installed_at, status: 'installed'});
        this.revision++;
        return {data: {cycleId: row.cycleId, moduleId: row.moduleId, duplicate: false}};
      }
      if (name === 'itech_module_end') {
        const row = this.cycles.find(c => c.cycleId === p.p_cycle);
        Object.assign(row, {endedAt: p.p_ended_at, status: 'ended'});
        this.revision++;
        return {data: {cycleId: row.cycleId, moduleId: row.moduleId, duplicate: false}};
      }
      if (name === 'itech_module_replace') {
        const cycleId = randomUUID();
        const item = {...p.p_request.replacement, recordId: cycleId, risAtEvent: ris, stockPart: part, inventoryOperationId: p.p_operation};
        this.workspace.replacement.push(item);
        this.workspace.inventory[0].quantity--;
        this.revision++;
        const row = {cycleId, moduleId: randomUUID(), serial: p.p_serial, part, printer, risAtEvent: ris,
          installedAt: p.p_installed_at, endedAt: null, status: 'installed', cancellation: null};
        this.cycles.push(row);
        return {data: {replacementId: cycleId, moduleId: row.moduleId, operationId: p.p_operation, revision: this.revision, balances: []}};
      }
      if (name === 'itech_module_cancel') {
        const row = this.cycles.find(c => c.cycleId === p.p_id);
        if (row.cancellation) return {data: {replacementId: p.p_id, revision: this.revision, duplicate: true}};
        if (p.p_kind === 'physical_return') this.workspace.inventory[0].quantity++;
        const at = new Date().toISOString();
        Object.assign(row, {status: 'voided', endedAt: row.endedAt || at, cancellation: {
          kind: p.p_kind, reason: p.p_reason, reference: p.p_reference, at
        }});
        this.revision++;
        if (this.dropNextConfirmation) {
          this.dropNextConfirmation = false;
          return {status: 503, error: {message: 'Synthetic connection loss after commit'}};
        }
        return {data: {replacementId: p.p_id, operationId: p.p_operation, revision: this.revision, duplicate: false}};
      }
      throw Error('Unexpected RPC ' + name);
    }
  };
}

async function openPanel(page, name) {
  const panel = page.locator('#p-' + name);
  if (!(await panel.isVisible())) await page.locator('button[aria-controls="p-' + name + '"]').click();
  await panel.waitFor();
}

async function exercise(page, fixture) {
  await page.goto(origin);
  await openPanel(page, 'replacement');
  const list = page.locator('#module-list');
  const action = page.locator('#module-action');
  const replace = page.locator('#replacement');
  const records = page.locator('#editable-replacement');
  const cardOn = date => records.locator(':scope > div').filter({
    has: page.locator('details > summary').filter({hasText: date})
  });
  const historicCard = cardOn('2026-01-01');
  await list.getByText(/Identidad pendiente/).waitFor();
  const summary = historicCard.locator('details').first();
  assert.equal(await summary.evaluate(d => d.open), false);
  assert.match(await summary.locator('summary').innerText(), /QA-PR-017.*QA-RIS-117.*QA-SP-200/);
  await summary.locator('summary').click();
  await summary.getByText(/Módulo instalado: histórico/).waitFor();
  const fullRecord = await summary.innerText();
  for (const caption of ['Fecha de registro:', 'Última actualización:', 'Identificador de movimiento:']) {
    assert(fullRecord.includes(caption), caption);
  }
  assert.doesNotMatch(fullRecord, /\b(Date|UpdateAT|Inventory Operation Id)\s*:/i);
  for (const width of [320, 390, 768]) {
    await page.setViewportSize({width, height: 844});
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), true);
    for (const input of ['installedOn', 'installedTime']) {
      const contained = await replace.locator('[name=' + input + ']').evaluate(el => {
        const field = el.getBoundingClientRect(), label = el.closest('label').getBoundingClientRect();
        return field.width > 0 && field.left >= label.left - 1 && field.right <= label.right + 1;
      });
      assert(contained, input + ' outside label at ' + width + 'px');
    }
  }
  await summary.locator('summary').click();
  await page.setViewportSize({width: 390, height: 844});
  await historicCard.getByRole('button', {name: 'Vincular serie física'}).click();
  await action.locator('[name=serial]').fill('QA-OLD-100');
  await action.locator('[name=time]').fill('08:00');
  await action.locator('[type=submit]').click();
  await list.getByText(/QA-OLD-100/).waitFor();
  assert.deepEqual(fixture.calls[0], {name: 'itech_module_link', params: {
    p_cycle: historicalId, p_serial: 'QA-OLD-100', p_installed_at: '2026-01-01T12:00:00.000Z'
  }});
  await historicCard.getByRole('button', {name: 'Cerrar instalación'}).click();
  await action.locator('[name=date]').fill('2026-01-02');
  await action.locator('[name=time]').fill('09:00');
  await action.locator('[type=submit]').click();
  await list.getByText(/Retirado/).waitFor();
  assert.equal(fixture.calls[1].params.p_ended_at, '2026-01-02T13:00:00.000Z');

  await replace.locator('[name=equipment]').selectOption(printer);
  await replace.locator('[name=old]').fill('Consumido');
  await replace.locator('[name=new]').fill('Módulo de prueba');
  await replace.locator('[name=moduleSerial]').fill(serial);
  await replace.locator('[name=stockSource]').selectOption(stockId);
  await replace.locator('[name=tech]').fill('QA');
  await replace.locator('[name=installedOn]').fill(day);
  await replace.locator('[name=installedTime]').fill('10:30');
  await replace.getByRole('button', {name: /Guardar Reemplazo/i}).click();
  await list.getByText(new RegExp(serial)).waitFor();
  const install = fixture.calls.find(c => c.name === 'itech_module_replace');
  assert.equal(install.params.p_serial, serial);
  assert.equal(install.params.p_installed_at, day + 'T14:30:00.000Z');
  assert.equal(install.params.p_request.recordId, stockId);
  assert.equal(install.params.p_request.replacement.equipment, printer);
  assert.equal(install.params.p_previous_cycle, null);
  assert.equal(fixture.workspace.inventory[0].quantity, 7);
  const cycle = fixture.cycles.find(c => c.serial === serial);

  await openPanel(page, 'inspection');
  const inspect = page.locator('#inspection');
  await inspect.locator('[name=equipment]').selectOption(printer);
  assert.equal(await inspect.locator('[name=moduleCycleId]').inputValue(), cycle.cycleId);
  await inspect.locator('[name=remaining]').fill('74');
  await inspect.locator('[name=tech]').fill('QA');
  await inspect.getByRole('button', {name: 'Guardar Lectura'}).click();
  await page.waitForFunction(() => window.__itechInventoryAPI.context()?.busy === false);
  assert.equal(fixture.workspace.inspection[0].moduleId, cycle.moduleId);
  assert.equal(fixture.workspace.inspection[0].moduleSerial, serial);

  await openPanel(page, 'replacement');
  const moduleCard = cardOn(day);
  await list.getByText(/Vida restante 74%/).waitFor();
  await moduleCard.getByRole('button', {name: 'Anular reemplazo'}).click();
  await action.locator('[name=kind]').selectOption('physical_return');
  await action.locator('[name=reason]').fill('QA devolución');
  await action.locator('[type=submit]').click();
  assert.equal(await action.locator('[name=reference]').evaluate(e => e.validity.valueMissing), true);
  assert.equal(fixture.calls.some(c => c.name === 'itech_module_cancel'), false);
  await action.locator('[name=reference]').fill('QA-REC-18');
  page.once('dialog', dialog => dialog.dismiss());
  await action.locator('[type=submit]').click();
  assert.equal(fixture.calls.some(c => c.name === 'itech_module_cancel'), false);

  fixture.dropNextConfirmation = true;
  page.once('dialog', dialog => dialog.accept());
  await action.locator('[type=submit]').click();
  await page.locator('#module-result').getByText(/sin confirmación/i).waitFor();
  await page.reload();
  await openPanel(page, 'inventory');
  await page.locator('#imc-recover').click();
  await page.locator('#imc-info').getByText(/sin duplicar/).waitFor();
  const cancels = fixture.calls.filter(c => c.name === 'itech_module_cancel');
  assert.equal(cancels.length, 2);
  assert.deepEqual(cancels[0], cancels[1]);
  assert.equal(cancels[1].params.p_id, cycle.cycleId);
  assert.equal(cancels[1].params.p_kind, 'physical_return');
  assert.equal(cancels[1].params.p_reference, 'QA-REC-18');
  assert.equal(fixture.workspace.inventory[0].quantity, 8);
  assert.equal(fixture.workspace.replacement.length, 2);
  await openPanel(page, 'replacement');
  await list.getByText(/Devolución física.*QA-REC-18/).waitFor();
  assert.equal(await moduleCard.getByRole('button', {name: 'Anular reemplazo'}).count(), 0);

  await historicCard.getByRole('button', {name: 'Anular reemplazo'}).click();
  await action.locator('[name=kind]').selectOption('documentary');
  await action.locator('[name=reason]').fill('QA corrección documental');
  page.once('dialog', dialog => dialog.accept());
  await action.locator('[type=submit]').click();
  await list.getByText(/Anulación documental.*corrección documental/).waitFor();
  assert.equal(fixture.workspace.inventory[0].quantity, 8);
  assert.equal(fixture.workspace.replacement.length, 2);

  await openPanel(page, 'catalog');
  await page.locator('#catalog-archived').check();
  page.once('dialog', dialog => dialog.accept());
  await page.getByRole('button', {name:'Archivar equipo',exact:true}).click();
  await page.getByRole('button', {name:'Reactivar equipo',exact:true}).waitFor();
  assert.equal(fixture.workspace.printer[0].archived,true);
  await page.reload();
  await openPanel(page, 'catalog');
  await page.locator('#catalog-archived').check();
  const reactivate=page.getByRole('button', {name:'Reactivar equipo',exact:true});
  await reactivate.waitFor();
  for (const section of ['inspection','replacement']) {
    assert.equal(await page.locator('#'+section+' [name=equipment] option[value="'+printer+'"]').count(),0);
  }
  page.once('dialog', dialog => dialog.accept());
  await reactivate.click();
  await page.getByRole('button', {name:'Archivar equipo',exact:true}).waitFor();
  for (const section of ['inspection','replacement']) {
    assert.equal(await page.locator('#'+section+' [name=equipment] option[value="'+printer+'"]').count(),1);
  }
  await openPanel(page,'inventory');
  await page.locator('#imc-list summary').filter({hasText:'Más opciones'}).click();
  const retire=page.locator('#imc-list').getByRole('button',{name:'Eliminar registro de prueba'});
  await retire.waitFor();
  await page.evaluate(()=>window.__itechInventoryRefresh());
  assert(await retire.isVisible(),'Inventory refresh collapsed the open actions');
  page.once('dialog',dialog=>dialog.dismiss());
  await retire.click();
  assert.equal(fixture.testRecords.length,1);
  const confirmRetirement=async dialog=>{
    if(dialog.type()==='prompt')await dialog.accept('QA del manifiesto');
    else {assert.match(dialog.message(),/saldo de prueba de 8/);await dialog.accept()}
  };
  page.on('dialog',confirmRetirement);
  await retire.click();
  await page.locator('#imc-info').getByText(/Baja de prueba confirmada/).waitFor();
  page.off('dialog',confirmRetirement);
  assert.equal(fixture.workspace.inventory[0].archived,true);
  assert.equal(await page.locator('#imc-total').textContent(),'0');
  fixture.canManage = false;
  await page.reload();
  await openPanel(page, 'replacement');
  await page.locator('#module-status').getByText(/supervisor/).waitFor();
  assert(await replace.getByRole('button', {name: /Guardar Reemplazo/i}).isDisabled());
  assert(await list.getByText(new RegExp(serial)).isVisible());
  assert.equal(await page.locator('#catalog-list button').filter({hasText:'Archivar equipo'}).count(),0);
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), true);
}

module.exports = {attachFixture, openPanel};
if (require.main === module) (async () => {
  const browser = await chromium.launch({executablePath: process.env.QA_CHROMIUM_PATH});
  try {
    const page = await browser.newPage({viewport: {width: 390, height: 844}, serviceWorkers: 'block'});
    page.setDefaultTimeout(10000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const fixture = createFixture();
    await attachFixture(page, fixture);
    try {
      await exercise(page, fixture);
    } catch (error) {
      console.error({calls: fixture.calls.map(c => c.name), errors,
        action: await page.locator('#module-result').textContent(),
        status: await page.locator('#module-status').textContent(),
        sync: await page.locator('#itech-status').textContent(),
        form: await page.locator('#replacement [role=status]').textContent()});
      throw error;
    }
    assert.deepEqual(errors, []);
    console.log('PASS Chromium: 320/390/768px replacement controls and cards, field vocabulary, linked installation and reading, cancellation retry, printer archive/reactivation, controlled test retirement and permissions (synthetic SDK).');
  } finally {
    await browser.close();
  }
})().catch(error => {console.error(error); process.exitCode = 1});
