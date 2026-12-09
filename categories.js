(function(){
'use strict';
const $=id=>document.getElementById(id), panel=$('p-categories');
if(!panel)return;
const list=$('cat-list'),status=$('cat-status'),form=$('cat-form'),search=$('cat-search');
let rows=[],owner=null,editing=null,busy=false,serial=0;
const api=()=>window.__itechCategoryAPI,ctx=()=>window.__itechInventoryAPI?.context();
const node=(tag,text)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;return n};
function reset(){editing=null;form.reset();form.elements.color.value='#547da6';form.elements.icon.value='folder';parents();$('cat-save').textContent='Crear categoría'}
function parents(){const p=form.elements.parent_id,old=editing?.parent_id||'';p.replaceChildren(new Option('Sin categoría superior',''));for(const c of rows.filter(c=>!c.archived&&c.id!==editing?.id))p.add(new Option(c.name,c.id));p.value=old}
function path(c){const names=[],seen=new Set();while(c&&!seen.has(c.id)){seen.add(c.id);names.unshift(c.name);c=rows.find(x=>x.id===c.parent_id)}return names.join(' / ')}
function draw(){list.replaceChildren();const q=search.value.trim().toLowerCase();for(const c of rows.filter(c=>($('cat-archived').checked||!c.archived)&&path(c).toLowerCase().includes(q))){const a=node('article');a.className='imc-card';const h=node('h3',path(c));h.style.borderLeft='4px solid '+c.color;h.style.paddingLeft='8px';a.append(h,node('p',c.description||''),node('p',c.archived?'Archivada':'Activa'));const edit=node('button','Editar');edit.type='button';edit.onclick=()=>{editing=c;for(const k of ['name','description','icon','color'])form.elements[k].value=c[k];parents();$('cat-save').textContent='Guardar cambios';form.scrollIntoView({block:'nearest'})};const toggle=node('button',c.archived?'Reactivar':'Archivar');toggle.type='button';toggle.onclick=()=>{if(confirm('¿Confirmar cambio de estado? Las piezas se conservan.'))save(c,c.archived?'reactivate':'archive',{})};edit.disabled=toggle.disabled=busy;a.append(edit,toggle);list.append(a)}}
async function refresh(){const o=ctx()?.owner;if(o!==owner){owner=o;rows=[];reset();draw()}if(!o||!api()||busy)return;const ticket=++serial;try{const data=await api().list();if(ticket!==serial||ctx()?.owner!==o)return;rows=data; if(!editing)parents();draw();status.textContent='Categorías sincronizadas'}catch(e){if(ticket===serial)status.textContent='Catálogo no disponible: '+e.message}}
async function save(c,action,data){if(busy||!ctx())return;busy=true;serial++;draw();$('cat-save').disabled=true;try{await api().mutate(c?.id||null,c?.updated_at||null,action,data);reset()}catch(e){status.textContent=e.message;return}finally{busy=false;$('cat-save').disabled=false;draw()}await refresh()}
form.onsubmit=e=>{e.preventDefault();const d=Object.fromEntries(new FormData(form));save(editing,editing?'edit':'create',d)};
$('cat-cancel').onclick=reset;search.oninput=draw;$('cat-archived').onchange=draw;$('cat-refresh').onclick=refresh;
setInterval(()=>{if(!panel.hidden)refresh();else if(ctx()?.owner!==owner)refresh()},9000);
window.__itechCategoryRefresh=refresh;
})();
