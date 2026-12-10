const {chromium}=require('playwright');const assert=require('node:assert/strict');const fs=require('node:fs');
(async()=>{const browser=await chromium.launch({headless:true,executablePath: process.env.QA_CHROMIUM_PATH});try{
const page=await browser.newPage({viewport:{width:390,height:844}});
await page.route('**/*',async route=>{const u=new URL(route.request().url());if(u.hostname!=='qa.local')return route.abort();const p=u.pathname==='/'?'index.html':u.pathname.slice(1);if(!fs.existsSync(p)||p.includes('..'))return route.abort();let body=fs.readFileSync(p);if(p==='index.html')body=body.toString().replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,'');await route.fulfill({body,contentType:p.endsWith('.html')?'text/html':p.endsWith('.js')?'application/javascript':p.endsWith('.png')?'image/png':'application/octet-stream'});});
await page.goto('http://qa.local/');
await page.evaluate(()=>{document.body.classList.remove('itech-locked');for(const panel of document.querySelectorAll('main > section[id^="p-"]'))document.querySelector('#nav').append(panel);window.render=()=>{};window.__itechReportContext=()=>({owner:'QA',revision:7,preparedBy:'QA',dataset:{printer:[],inspection:[],inventory:[{part:'QA-PDF-001',quantity:3,description:'Synthetic fixture'}],replacement:[]}});window.__itechInventoryAPI={context:()=>({owner:'QA',inventory:[{recordId:'qa',part:'QA-PDF-001',quantity:3,location:'QA'}]})};document.querySelector('#p-inventory').hidden=false;});
await page.addScriptTag({url:'http://qa.local/record-fields.js'});
await page.addScriptTag({url:'http://qa.local/inventory.js'});await page.getByRole('button',{name:'Recibir mercancía',exact:true}).click();await page.getByRole('button',{name:'Continuar a recepción'}).waitFor();
for(const width of [320,390,768]){await page.setViewportSize({width,height:844});assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'Horizontal overflow at '+width);}
await page.evaluate(()=>{document.querySelector('#p-inventory').hidden=true;document.querySelector('#p-report').hidden=false;});
await page.addScriptTag({url:'http://qa.local/reports.js'});await page.locator('#report-type').selectOption('inventory');await page.locator('#create-report').click();await page.locator('#report').getByText('QA-PDF-001',{exact:false}).waitFor();assert(await page.locator('#print-report').isEnabled());await page.emulateMedia({media:'print'});assert(await page.locator('#report').isVisible(),'Report hidden in print media');await page.pdf({path:'qa-report.pdf',printBackground:true,preferCSSPageSize:true});assert(fs.statSync('qa-report.pdf').size>1000);console.log('PASS synthetic browser inventory, mobile overflow and rendered PDF');
await page.emulateMedia({media:'screen'});
await page.evaluate(()=>{
 const printerId='00000000-0000-4000-8000-000000000300';
 const dataset={printer:[{recordId:printerId,machine:'PR-300',ris:'129'}],inspection:[],inventory:[],replacement:[]};
 window.__itechReportContext=()=>({owner:'QA',revision:7,preparedBy:'QA',dataset});
 window.__itechCatalogAPI={state:async()=>({revision:7,prs:dataset.printer,prTypes:[],assignments:[]})};
 window.__itechPMReports={execution:async()=>({revision:7,entries:[
  {machine:'PR-300',printerId,plannedRis:'127',risAtEvent:'128',pmAction:'inspect',pmEvidence:'QA-MANTENIMIENTO-PM'}
 ]})};
});
await page.locator('#report-type').selectOption('pmExecution');
await page.locator('#create-report').click();
await page.locator('#report').getByText('QA-MANTENIMIENTO-PM',{exact:false}).waitFor();
const pmPreview=await page.locator('#report').innerText();
for(const text of ['RIS planificado: 127','RIS de la intervención: 128','RIS actual: 129'])assert(pmPreview.includes(text));
const file=page.waitForEvent('download');
await page.locator('#excel-report').click();
await (await file).saveAs('qa-pm-execution.xlsx');
await page.emulateMedia({media:'print'});
await page.pdf({path:'qa-pm-execution.pdf',printBackground:true,preferCSSPageSize:true});
console.log('PASS PM report PDF layout and Excel download with planned, event and current RIS');
}finally{await browser.close()}})().catch(e=>{console.error(e);process.exitCode=1});
