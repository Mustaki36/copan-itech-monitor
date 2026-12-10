// Chromium runs the shipped app and journals. The SDK transport is bound exclusively
// to two SQL-session identities in the disposable PostgreSQL integration database.
const assert=require('node:assert/strict');
const {chromium}=require('playwright');
const {attachFixture,openPanel}=require('./module-lifecycle-browser.cjs');
const {json,quote,supervisor,technician}=require('./ris-pr-catalog-db.cjs');

function transport(owner) {
  return {
    owner, lost:false, transfers:[],
    async readTable(table) {
      if(table==='itech_workspace') return {data:await json(owner,"select jsonb_build_object('dataset',dataset,'revision',revision) from public.itech_workspace where id='main'")};
      if(table==='itech_members') return {data:await json(owner,'select to_jsonb(m) from public.itech_members m where user_id=auth.uid()')};
      if(['itech_storage_locations','itech_categories'].includes(table)) return {data:[]};
      throw Error('Unexpected read '+table);
    },
    async rpc(name,params) {
      if(name==='itech_module_state'||name==='itech_catalog_state') return {data:await json(owner,'select public.'+name+'()')};
      if(name==='itech_inventory_history') return {data:{rows:[]}};
      assert.equal(name,'itech_catalog_apply');
      const {p_operation,p_expected,p_request}=params;
      let data;
      try {
        data=await json(owner,'select public.itech_catalog_apply('+quote(p_operation)+','+Number(p_expected)+','+quote(JSON.stringify(p_request))+'::jsonb)');
      } catch(error) {return {error:{code:error.stderr.match(/ERROR:\s+(\w{5}):/)?.[1],message:error.stderr}};}
      if(p_request.action==='assign') this.transfers.push(params);
      if(this.lost) {this.lost=false;throw Error('Network response interrupted after database commit');}
      return {data};
    }
  };
}
async function run() {
  assert.equal(process.env.PGDATABASE,'module_release_qa');
  assert(['localhost','127.0.0.1','::1'].includes(process.env.PGHOST));
  const browser=await chromium.launch({executablePath:process.env.QA_CHROMIUM_PATH});
  let first,second;
  try {
    first=await browser.newContext({viewport:{width:320,height:844},serviceWorkers:'block'});
    second=await browser.newContext({viewport:{width:390,height:844},serviceWorkers:'block'});
    const writer=transport(supervisor),reader=transport(technician);
    async function open(context,transport) {
      const page=await context.newPage();
      page.setDefaultTimeout(18000);
      await attachFixture(page,transport);
      await page.goto('http://localhost/');
      return page;
    }
    const [a,b]=await Promise.all([open(first,writer),open(second,reader)]);
    await openPanel(a,'catalog');
    await openPanel(b,'catalog');
    await b.locator('#catalog-list article').first().waitFor();
    assert.equal(await b.locator('#catalog-new-ris').isVisible(),false);
    const form=a.locator('#catalog-edit-form');
    async function create(kind,code,fields) {
      await a.locator('#catalog-new-'+kind).click();
      await form.locator('[name=code]').fill(code);
      for(const [key,value] of Object.entries(fields)) {
        const field=form.locator('[name='+key+']');
        if(key==='typeId') await field.selectOption({label:value});
        else await field.fill(value);
      }
      await form.locator('[type=submit]').click();
      await form.waitFor({state:'hidden'});
    }
    await create('ris','131',{label:'QA recepción'});
    await create('ris','132',{label:'QA entrega'});
    assert.equal(await b.locator('#catalog-types').isVisible(),false);
    await a.locator('#catalog-types > summary').click();
    await a.locator('#catalog-new-type').click();
    const typeForm=a.locator('#catalog-type-form');
    await typeForm.locator('[name=label]').fill('Transporte QA');
    await typeForm.locator('[type=submit]').click();
    await typeForm.waitFor({state:'hidden'});
    await a.locator('#catalog-type-list').getByRole('heading',{name:'Transporte QA'}).waitFor();
    await a.locator('#catalog-types > summary').click();
    await create('pr','PR-302',{typeId:'Transporte QA'});
    await create('pr','PR-301',{typeId:'Printer',model:'QA DOM',serial:'QA-SN-301'});
    const pr=a.locator('#catalog-list article').filter({has:a.getByRole('heading',{name:'PR-301',exact:true})});
    await pr.getByRole('button',{name:'Ver asignaciones'}).click();
    const assignment=a.locator('#printer-assignment-form');
    await assignment.locator('[name=risId]').selectOption({label:'RIS 131 · QA recepción'});
    a.once('dialog',d=>d.accept());
    await assignment.locator('[type=submit]').click();
    await a.locator('#assignment-history strong').filter({hasText:'Asignación inicial · RIS 131'}).waitFor();
    await openPanel(b,'printer');
    const peer=b.locator('#printer-assignment-form [name=printerId]');
    await b.waitForFunction(()=>Array.from(document.querySelector('#printer-assignment-form [name=printerId]').options).some(o=>o.text==='PR-301'));
    await peer.selectOption({label:'PR-301'});
    await b.locator('#assignment-details p').filter({hasText:'RIS actual · 131'}).waitFor();
    await assignment.locator('[name=risId]').selectOption({label:'RIS 132 · QA entrega'});
    writer.lost=true;
    a.once('dialog',d=>d.accept());
    await assignment.locator('[type=submit]').click();
    await a.locator('#assignment-recover').waitFor();
    await b.locator('#assignment-details p').filter({hasText:'RIS actual · 132'}).waitFor();
    // Closing and reopening a page keeps the device journal but discards all in-memory state.
    await a.close();
    const resumed=await open(first,writer);
    await openPanel(resumed,'printer');
    await resumed.locator('#assignment-recover').click();
    await resumed.locator('#assignment-status').getByText(/confirmada/).waitFor();
    assert.equal(writer.transfers.length,3);
    assert.deepEqual(writer.transfers[1],writer.transfers[2]);
    await resumed.locator('#printer-assignment-form [name=printerId]').selectOption({label:'PR-301'});
    await resumed.locator('#assignment-history li').nth(1).waitFor();
    assert.equal(await resumed.locator('#assignment-history li').count(),2);
    for (const [page,width] of [[resumed,320],[b,390]]) {
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'Overflow at '+width);
      const selects=page.locator('#printer-assignment-form select');
      for (const select of await selects.all()) assert(await select.evaluate(el=>el.labels.length>0));
    }
    await openPanel(resumed,'catalog');
    await resumed.locator('#catalog-search').fill('Transporte QA');
    const equipment=resumed.locator('#catalog-list article').filter({has:resumed.getByRole('heading',{name:'PR-302',exact:true})});
    await equipment.getByRole('button',{name:'Ver asignaciones'}).click();
    const general=resumed.locator('#catalog-assignment-form');
    for (const [dest,label] of [['131 · QA recepción','Asignación inicial · RIS 131'],['132 · QA entrega','Traslado · RIS 131 → RIS 132']]) {
      await general.locator('[name=risId]').selectOption({label:'RIS '+dest});
      resumed.once('dialog',d=>d.accept());
      await general.locator('[type=submit]').click();
      await resumed.locator('#catalog-assignment-history strong').filter({hasText:label}).waitFor();
    }
    assert(await resumed.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'Overflow in general PR catalog at 320 px');
    await resumed.locator('#catalog-search').fill('132');
    const risCard=resumed.locator('#catalog-list article').filter({has:resumed.getByRole('heading',{name:'RIS 132',exact:true})});
    await risCard.getByText(/PR asociados.*PR-301.*PR-302/).waitFor();
    await openPanel(resumed,'printer');
    const special=resumed.locator('#printer-assignment-form select[name=printerId]');
    assert.equal(await special.locator('option',{hasText:'PR-302'}).count(),0);
    assert.equal(await special.locator('option',{hasText:'PR-301'}).count(),1);
    for(const panel of ['inspection','replacement']) {
      await openPanel(resumed,panel);
      const options=resumed.locator('#'+panel+' select[name=equipment] option');
      assert.equal(await options.filter({hasText:'PR-302'}).count(),0);
      assert.equal(await options.filter({hasText:'PR-301'}).count(),1);
    }
    await openPanel(resumed,'report');
    await resumed.locator('#report-type').selectOption('printerTransfers');
    await resumed.locator('#create-report').click();
    await resumed.locator('#report').getByText('PR-301',{exact:false}).first().waitFor();
    await resumed.locator('#report').getByText('PR-302',{exact:false}).first().waitFor();
    const download=resumed.waitForEvent('download');
    await resumed.locator('#excel-report').click();
    await (await download).saveAs('qa-catalog-transfers.xlsx');
    await resumed.emulateMedia({media:'print'});
    await resumed.pdf({path:'qa-catalog-transfers.pdf',printBackground:true,preferCSSPageSize:true});
    console.log('PASS Chromium/PostgreSQL: two independent browser contexts and accounts, 320/390 px, create, assign, transfer, second client refresh, close/reopen, lost response replay (same UUID) general PR transfers, printer-only selectors and rendered PDF/XLSX');
  } finally {await browser.close();}
}
run().catch(e=>{console.error(e);process.exitCode=1;});
