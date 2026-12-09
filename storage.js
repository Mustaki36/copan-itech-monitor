(function(){
'use strict';
const $=id=>document.getElementById(id),panel=$('p-storage');if(!panel)return;
const form=$('storage-form'),map=$('storage-map'),status=$('storage-status'),search=$('storage-search'),filter=$('storage-filter');
let rows=[],owner=null,editing=null,busy=false,ticket=0;
const ctx=()=>window.__itechInventoryAPI?.context(),api=()=>window.__itechStorageAPI;
const labels={active:'Verificada',unverified:'Por verificar',out_of_service:'Fuera de servicio',archived:'Archivada'};
const el=(tag,t)=>{const n=document.createElement(tag);if(t!=null)n.textContent=t;return n};
function reset(){editing=null;form.reset();for(const k of ['code','module','slot'])form.elements[k].disabled=false}
function deepLink(r){const u=new URL(location.href);u.search='';u.hash='';u.searchParams.set('storage',r.code);return u.href}
function showLocation(r){editing=r;for(const k of ['code','module','slot','area','description','status','note'])form.elements[k].value=r[k];for(const k of ['code','module','slot'])form.elements[k].disabled=true;const detail=$('storage-detail');detail.replaceChildren(document.createTextNode(r.code+' | '+r.description+' | '+r.note));const link=el('a','Enlace directo a '+r.code);link.href=deepLink(r);detail.append(el('br'),link);form.scrollIntoView({block:'nearest'})}
let deepOpened=false;
function draw(){map.replaceChildren();const q=search.value.trim().toLowerCase();for(const m of [...new Set(rows.map(r=>r.module))]){const section=el('section'),grid=el('div');grid.style.cssText='display:grid;grid-template-columns:repeat(auto-fit,minmax(110px,1fr));gap:8px';section.append(el('h3','Módulo '+m),grid);for(const r of rows.filter(r=>r.module===m&&(!filter.value||r.status===filter.value)&&[r.code,r.area,r.description].join(' ').toLowerCase().includes(q))){const b=el('button',r.code+' · '+r.area+' · '+labels[r.status]);b.type='button';b.style.cssText='white-space:normal;min-height:64px';b.disabled=busy;b.onclick=()=>showLocation(r);grid.append(b)}if(grid.childElementCount)map.append(section)}}
async function refresh(){const o=ctx()?.owner;if(o!==owner){owner=o;deepOpened=false;rows=[];reset();draw()}if(!o||busy)return;const t=++ticket;try{const data=await api().list();if(t!==ticket||ctx()?.owner!==o)return;rows=data;draw();const code=new URLSearchParams(location.search).get('storage');if(code&&!deepOpened){const r=rows.find(x=>x.code===code);if(r){deepOpened=true;const nav=[...document.querySelectorAll('#nav button')].find(b=>b.textContent.includes('Storage Management'));nav?.click();showLocation(r)}}status.textContent=rows.length+' ubicaciones sincronizadas'}catch(e){status.textContent=e.message}}
form.onsubmit=async e=>{e.preventDefault();if(busy||!ctx())return;busy=true;ticket++;draw();$('storage-save').disabled=true;try{await api().mutate(editing?.id||null,editing?.updated_at||null,Object.fromEntries(new FormData(form)));reset();$('storage-detail').textContent=''}catch(e){status.textContent=e.message;return}finally{busy=false;$('storage-save').disabled=false;draw()}await refresh()};
search.oninput=draw;filter.onchange=draw;$('storage-refresh').onclick=refresh;$('storage-new').onclick=()=>{reset();$('storage-detail').textContent='';form.scrollIntoView({block:'nearest'})};
setInterval(()=>{if(!panel.hidden||ctx()?.owner!==owner)refresh()},9000);
})();
