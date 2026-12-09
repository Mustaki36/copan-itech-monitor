/* COPAN i-TECH MONITOR v0.5.0-dev | unified shared workspace */
(function(){
'use strict';
const PROJECT_URL='https://ibfumrtndydhosceiakx.supabase.co',KEY='sb_publishable_Vf8gNc33xN6010FIPg-z2g_e_AdJAEp';
const FIELDS=['printer','inspection','inventory','replacement'];
const $=id=>document.getElementById(id);
const clone=x=>JSON.parse(JSON.stringify(x));
const valid=x=>x&&FIELDS.every(k=>Array.isArray(x[k]));
let api=null,member=null,rev=null,queue=Promise.resolve(),pending=0,frozen=false,loading=false,source=null,recovery=false;
const style=document.createElement('style');
style.textContent='.itech-locked main>:not(#itech-auth){display:none!important}#itech-auth[hidden],#itech-import[hidden],#itech-actions[hidden]{display:none!important}#itech-auth input{width:100%;background:#fff;color:#15273c;border-radius:8px;padding:14px;margin:7px 0 15px}#itech-auth label{display:block}#itech-auth button,#itech-actions button{min-height:44px;margin:7px}#itech-auth summary{cursor:pointer;color:#9dd2ff;padding:12px;font-weight:bold}#itech-auth{max-width:800px;margin:15px auto}#itech-status{font-size:14px;color:#9ee4ae;line-height:1.5}#itech-status.error{color:#ffb1b1}#itech-status.wait{color:#ffe0a0}#itech-import{border:1px solid #5b80a5;padding:15px;border-radius:10px}.itech-frozen #nav{opacity:.5;pointer-events:none}@media print{#itech-auth,#itech-status,#itech-actions,#itech-import,#itech-logout{display:none!important}}';
document.head.append(style);
const auth=document.createElement('section');auth.id='itech-auth';
auth.innerHTML='<h2>Iniciar sesión · COPAN i-TECH MONITOR</h2><p>Acceso a la aplicación completa con inventario compartido.</p><p id="itech-login-status" role="status">Conectando…</p><form id="itech-login"><label>Correo electrónico<input name="email" type="email" autocomplete="username" required></label><label>Contraseña<input name="password" type="password" autocomplete="current-password" required></label><button>Iniciar sesión</button><button type="button" id="itech-forgot">Recuperar contraseña</button></form><form id="itech-reset" hidden><label>Nueva contraseña<input name="password" type="password" minlength="12" required autocomplete="new-password"></label><label>Confirmar contraseña<input name="confirm" type="password" minlength="12" required autocomplete="new-password"></label><button>Guardar nueva contraseña</button></form><details id="itech-register"><summary>Crear cuenta nueva</summary><form id="itech-signup"><label>Nombre completo<input name="name" required></label><label>Correo<input name="email" type="email" required></label><label>Contraseña (mínimo 12 caracteres)<input name="password" type="password" minlength="12" required></label><label>Confirmar contraseña<input name="confirm" type="password" minlength="12" required></label><button>Crear cuenta</button></form><p>La cuenta requiere aprobación del administrador.</p></details><p>Tu inventario local no se borra ni se importa automáticamente.</p>';
document.querySelector('main').prepend(auth);
document.body.classList.add('itech-locked');
const syncBtn=$('sync-open'),syncParent=syncBtn.parentNode;
syncBtn.textContent='Abrir inventario compartido';
const oldNotice=syncParent.querySelector('p');if(oldNotice)oldNotice.textContent='Aplicación integrada con Supabase · Acceso autorizado.';
const status=document.createElement('p');status.id='itech-status';status.setAttribute('role','status');status.textContent='Sin sesión';syncParent.append(status);
const buttons=document.createElement('div');buttons.id='itech-actions';buttons.hidden=true;buttons.innerHTML='<button id="itech-download" type="button">Descargar cambios pendientes</button><button id="itech-reload" type="button">Recargar desde servidor</button>';syncParent.append(buttons);
const importBox=document.createElement('section');importBox.id='itech-import';importBox.hidden=true;auth.after(importBox);
function report(message,mode){status.textContent=message;status.className=mode||''}
function info(message){$('itech-login-status').textContent=message}
function exportFile(x,filename){const u=URL.createObjectURL(new Blob([JSON.stringify(x,null,2)],{type:'application/json'}));const a=document.createElement('a');a.href=u;a.download=filename;a.click();setTimeout(()=>URL.revokeObjectURL(u),1000)}
const local=()=>{try{const x=JSON.parse(localStorage.getItem('itech-monitor-v1')||'null');return valid(x)?x:null}catch{return null}};
function savePending(x){localStorage.setItem('itech-shared-pending-v1',JSON.stringify({at:new Date().toISOString(),baseRevision:rev,dataset:x}))}
function syncSave(x){
 savePending(x);
 pending++;
 report('Guardando en Supabase…','wait');
 queue=queue.then(async()=>{
   if(frozen)return;
   const expected=rev;
   const result=await api.from('itech_workspace').update({dataset:x,revision:expected+1,updated_at:new Date().toISOString(),updated_by:member.user_id}).eq('id','main').eq('revision',expected).select('revision').maybeSingle();
   if(result.error)throw result.error;
   if(!result.data)throw Error('Conflicto: otro usuario modificó los datos. No se sobrescribió su trabajo.');
   rev=Number(result.data.revision);source=clone(x);pending--;
   if(!pending){localStorage.removeItem('itech-shared-pending-v1');localStorage.setItem('itech-shared-cache-v1',JSON.stringify({revision:rev,dataset:source}));report('Sincronizado · revisión '+rev+' · disponible en otros dispositivos.')}
 }).catch(e=>{frozen=true;document.body.classList.add('itech-frozen');buttons.hidden=false;report('ERROR DE SINCRONIZACIÓN: '+e.message+'. Tu cambio quedó respaldado en este dispositivo.','error')});
}
window.__itechSave=function(){
 if(!member||rev===null||frozen)throw Error('Sesión o sincronización no disponible');
 if(!valid(db))throw Error('Datos inválidos');
 syncSave(clone(db));
};
async function fetchWorkspace(){
 const r=await api.from('itech_workspace').select('dataset,revision').eq('id','main').single();
 if(r.error)throw r.error;
 if(!valid(r.data.dataset))throw Error('Formato del servidor inválido');
 return r.data;
}
function showImport(){
 const d=local(),count=d?FIELDS.reduce((n,k)=>n+d[k].length,0):0;
 importBox.replaceChildren();
 importBox.hidden=!(count&&rev===0&&FIELDS.every(k=>source[k].length===0));
 if(importBox.hidden)return;
 const h=document.createElement('h3');h.textContent='Migración de registros locales';
 const p=document.createElement('p');p.textContent='Encontré '+count+' registros guardados en este dispositivo. Verifica que sean registros reales antes de enviarlos al inventario compartido.';
 const preview=document.createElement('details');const summary=document.createElement('summary');summary.textContent='Revisar registros antes de importar';preview.append(summary);for(const k of FIELDS){const title=document.createElement('h4');title.textContent=k+' ('+d[k].length+')';preview.append(title);for(const item of d[k]){const p=document.createElement('p');p.textContent=formatRecord(item);preview.append(p)}}const b=document.createElement('button');b.textContent='Importar '+count+' registros';
 b.onclick=()=>{if(pending||frozen)return;if(!confirm('¿Estos '+count+' registros son reales y autorizas migrarlos al inventario compartido?'))return;db=clone(d);render();syncSave(clone(d));importBox.hidden=true};
 const e=document.createElement('button');e.textContent='Descargar copia local';e.onclick=()=>exportFile(d,'ITM-RESPALDO-LOCAL.json');
 importBox.append(h,p,preview,b,e);
}
async function pull(force){
 if(!member||loading||(!force&&(pending||frozen)))return;
 loading=true;
 try{
  const r=await fetchWorkspace();
  if(!force&&(pending||frozen))return;
  if(force||rev!==Number(r.revision)){rev=Number(r.revision);source=clone(r.dataset);db=clone(r.dataset);render();showImport()}
  if(!frozen)report('Conectado · revisión '+rev+' · última consulta '+new Date().toLocaleTimeString('es-PR')+'.');
 }finally{loading=false}
}
async function authorize(session){
 if(!session||!session.user)throw Error('La sesión no está disponible');
 const m=await api.from('itech_members').select('user_id,display_name,role,active').eq('user_id',session.user.id).eq('active',true).maybeSingle();
 if(m.error)throw m.error;
 if(!m.data)throw Error('Cuenta pendiente de autorización del administrador.');
 member=m.data;
 const r=await fetchWorkspace();rev=Number(r.revision);source=clone(r.dataset);db=clone(r.dataset);
 render();document.body.classList.remove('itech-locked','itech-frozen');auth.hidden=true;frozen=false;buttons.hidden=true;
 report('Conectado: '+member.display_name+' · revisión '+rev+' · sincronización activa');
 showImport();
 if(!$('itech-logout')){
  const b=document.createElement('button');b.id='itech-logout';b.textContent='Cerrar sesión';
  b.onclick=async()=>{if(pending)return report('Hay operaciones pendientes; verifica la sincronización antes de salir.','wait');await api.auth.signOut();location.reload()};
  syncParent.append(b);
 }
}
syncBtn.onclick=()=>{
 if(!member)return auth.scrollIntoView({behavior:'smooth'});
 const panel=$('p-inventory');
 if(panel.hidden)document.querySelector('button[aria-controls="p-inventory"]')?.click();
 else panel.scrollIntoView({behavior:'smooth'});
};
$('itech-download').onclick=()=>{const d=localStorage.getItem('itech-shared-pending-v1');if(d)exportFile(JSON.parse(d),'ITM-CAMBIOS-PENDIENTES.json')};
$('itech-reload').onclick=async()=>{
 if(!confirm('Los cambios no sincronizados seguirán respaldados localmente. ¿Recargar desde el servidor?'))return;
 try{await pull(true);pending=0;frozen=false;document.body.classList.remove('itech-frozen');buttons.hidden=true;report('Última revisión del servidor cargada. Mantén el respaldo local si necesitas recuperar ediciones.','wait')}catch(e){report(e.message,'error')}
};
$('itech-login').onsubmit=async e=>{
 e.preventDefault();if(!api)return info('Supabase todavía no está disponible');
 const f=new FormData(e.target);info('Validando cuenta…');
 try{const a=await api.auth.signInWithPassword({email:String(f.get('email')).trim(),password:String(f.get('password'))});if(a.error)throw a.error;await authorize(a.data.session);e.target.reset()}
 catch(err){info(err.code==='invalid_credentials'?'Correo o contraseña incorrectos.':err.message)}
};
$('itech-forgot').onclick=async()=>{
 const e=$('itech-login').elements.email;if(!e.value||!e.checkValidity())return e.reportValidity();
 if(!api)return info('Sin conexión');
 try{const r=await api.auth.resetPasswordForEmail(e.value.trim(),{redirectTo:new URL('./index.html',location.href).href});if(r.error)throw r.error;info('Solicitud enviada. Si la cuenta existe, recibirás un correo de recuperación.')}catch(err){info(err.message)}
};
$('itech-reset').onsubmit=async e=>{
 e.preventDefault();const f=e.target.elements;if(f.password.value!==f.confirm.value)return info('Las contraseñas no coinciden');
 try{const r=await api.auth.updateUser({password:f.password.value});if(r.error)throw r.error;recovery=false;e.target.hidden=true;$('itech-login').hidden=false;$('itech-register').hidden=false;history.replaceState(null,'',location.pathname);info('Contraseña actualizada. Puedes iniciar sesión.');await api.auth.signOut()}catch(err){info(err.message)}
};
$('itech-signup').onsubmit=async e=>{
 e.preventDefault();const f=new FormData(e.target);if(f.get('password')!==f.get('confirm'))return info('Las contraseñas no coinciden');
 try{const r=await api.auth.signUp({email:String(f.get('email')).trim(),password:String(f.get('password')),options:{emailRedirectTo:new URL('./index.html',location.href).href,data:{display_name:String(f.get('name'))}}});if(r.error)throw r.error;if(r.data.session)await api.auth.signOut();e.target.reset();info('Registro procesado. Confirma el correo y solicita autorización al administrador.')}catch(err){info(err.message)}
};
setInterval(()=>{if(member&&!frozen&&!pending)pull(false).catch(e=>report('Error consultando servidor: '+e.message,'error'))},9000);
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&member&&!pending)pull(false).catch(()=>{})});
(async()=>{
 try{
 const lib=await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.49.4/+esm');
 api=lib.createClient(PROJECT_URL,KEY,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
 api.auth.onAuthStateChange((ev,s)=>{
  if(ev==='PASSWORD_RECOVERY'&&s){recovery=true;document.body.classList.add('itech-locked');auth.hidden=false;$('itech-login').hidden=true;$('itech-register').hidden=true;$('itech-reset').hidden=false;info('Introduce la nueva contraseña.')}
  if(ev==='SIGNED_OUT'&&!recovery){member=null;document.body.classList.add('itech-locked');auth.hidden=false;}
 });
 const s=await api.auth.getSession();if(s.error)throw s.error;
 if(s.data.session&&!recovery){try{await authorize(s.data.session)}catch(e){info(e.message);report('Sesión no autorizada: '+e.message,'error')}}
 else if(!recovery){info('Inicia sesión para trabajar en la aplicación completa.');report('Inicia sesión para acceder al inventario compartido.','wait')}
 }catch(e){info('Error de conexión: '+e.message);report('Supabase no disponible. Los registros locales se conservan.','error')}
})();
})();