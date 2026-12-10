'use strict';
// Pure lifecycle projection; no production writes, no invented manufacturer serials.
function projectModules(dataset){
 const rows=[], conflicts=[], seen=new Set();
 for(const r of dataset.replacement||[]){
  if(!r.recordId||!r.equipment){conflicts.push({reason:'missing_identity',recordId:r.recordId||null});continue}
  if(seen.has(r.recordId)){conflicts.push({reason:'duplicate_record',recordId:r.recordId});continue}
  seen.add(r.recordId);
  rows.push({cycleId:r.recordId,moduleId:r.moduleId||null,serial:r.moduleSerial||null,part:r.stockPart||null,printer:r.equipment,risAtEvent:r.risAtEvent||null,installedOn:r.installedOn||null,status:r.voidedAt?'voided':'unverified',identityVerified:!!(r.moduleId&&r.moduleSerial)});
 }
 return {rows,conflicts};
}
function cancellationRequest(record,kind,reason,reference){
 if(!record?.recordId||!record.inventoryOperationId||record.voidedAt)throw Error('Invalid replacement');
 if(!['documentary','physical_return'].includes(kind)||typeof reason!=='string'||!reason.trim())throw Error('Reason and disposition required');
 if(kind==='physical_return'&&(!reference||!reference.trim()))throw Error('Physical return reference required');
 // Intent only: do not call legacy reverse as a substitute for cancellation.
 return {replacementId:record.recordId,originalOperationId:record.inventoryOperationId,kind,reason:reason.trim(),reference:(reference||'').trim()};
}
module.exports={projectModules,cancellationRequest};
