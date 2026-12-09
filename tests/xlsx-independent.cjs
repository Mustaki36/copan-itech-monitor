const fs=require('node:fs');const {buildReport,workbook}=require('../reports.js');
const ctx={revision:7,preparedBy:'QA',dataset:{printer:[],inspection:[],inventory:[{part:'QA-XLSX-001',quantity:3,description:'=1+1'}],replacement:[]},movements:[]};
fs.writeFileSync(process.argv[2]||'qa-independent.xlsx',workbook(buildReport(ctx,'all','2026-12-09T12:00:00Z')));
