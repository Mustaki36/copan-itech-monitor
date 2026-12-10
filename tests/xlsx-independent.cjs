const fs=require('node:fs');const {buildReport,workbook}=require('../reports.js');
const ctx={revision:7,preparedBy:'QA',dataset:{printer:[],inspection:[],inventory:[{part:'QA-XLSX-001',quantity:3,description:'=1+1'}],replacement:[]},movements:[]};
const printer={machine:'PR-300',recordId:'00000000-0000-4000-8000-000000000300',ris:'129'};
ctx.dataset.printer=[printer];
ctx.dataset.inspection=[{equipment:'PR-300',risAtEvent:'128',remaining:71}];
ctx.catalog={revision:ctx.revision,printers:[printer],assignments:[
 {printerId:printer.recordId,pr:'PR-300',ris:'128',endedAt:'2026-12-08T18:00:00Z',source:'legacy_observed'},
 {printerId:printer.recordId,pr:'PR-300',fromRis:'128',ris:'129',startedAt:'2026-12-08T18:00:00Z',actor:'QA',operationId:'QA-OP'}
]};
fs.writeFileSync(process.argv[2]||'qa-independent.xlsx',workbook(buildReport(ctx,'all','2026-12-09T12:00:00Z')));
