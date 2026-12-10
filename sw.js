/* COPAN i-TECH MONITOR v0.02.4-dev */
const C='itech-v0024-pr-types-0615';
const CORE=['./','./index.html','./unified.js?v=0615','./catalog-ui.js?v=0615','./inventory.js?v=0615','./reports.js?v=0615','./categories.js?v=0615','./qr-local.js?v=0605','./storage.js?v=0615','./module-ui.js?v=0615','./record-fields.js?v=0615','./logo-000.png','./F6268AEB-E450-4589-97FE-E26D6BB4E298.png','./manifest.webmanifest'];
self.addEventListener('install',e=>e.waitUntil(caches.open(C).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('itech-')&&x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
 const url=new URL(e.request.url);
 if(e.request.method!=='GET'||url.origin!==self.location.origin)return;
 if(/\/(collab-test|acceso-0419)\.html$/.test(url.pathname)||url.searchParams.has('update')||url.pathname.includes('/pm/')){e.respondWith(fetch(e.request,{cache:'no-store'}));return}
 e.respondWith(fetch(e.request,{cache:'no-store'}).then(r=>{
  if(r.ok){const copy=r.clone();e.waitUntil(caches.open(C).then(c=>c.put(e.request,copy)).catch(()=>{}))}
  return r;
 }).catch(()=>caches.match(e.request).then(r=>r||(e.request.mode==='navigate'?caches.match('./index.html'):Response.error()))));
});