const {createClient}=require('@supabase/supabase-js');const assert=require('node:assert/strict');
const url=process.env.API_URL;assert.equal(new URL(url).hostname,'127.0.0.1');
const options={auth:{persistSession:false,autoRefreshToken:false}};
const admin=createClient(url,process.env.SERVICE_ROLE_KEY,options);
const client=()=>createClient(url,process.env.ANON_KEY,options);
const ok=r=>{if(r.error)throw r.error;return r.data};
(async()=>{const a=client(),b=client(),outsider=client();const password='Local-QA-only-2026!';
for(const [i,c] of [a,b,outsider].entries()){const email='qa'+i+'@example.test';const u=ok(await admin.auth.admin.createUser({email,password,email_confirm:true})).user;if(i<2)ok(await admin.from('qa_members').insert({user_id:u.id}));ok(await c.auth.signInWithPassword({email,password}));assert.equal(ok(await c.auth.getUser()).user.id,u.id);}
assert.notEqual(ok(await a.auth.getUser()).user.id,ok(await b.auth.getUser()).user.id);
assert.equal(ok(await outsider.from('qa_workspace').select('*')).length,0);
let resolveEvent;const event=new Promise(resolve=>{resolveEvent=resolve});await b.realtime.setAuth(ok(await b.auth.getSession()).session.access_token);
let readyResolve;const ready=new Promise(r=>readyResolve=r);
const channel=b.channel('qa-workspace').on('system',{},p=>{console.log('Realtime system:',p.status,p.extension,p.message);if(p.status==='ok'&&p.extension==='postgres_changes')readyResolve();}).on('postgres_changes',{event:'UPDATE',schema:'public',table:'qa_workspace'},p=>resolveEvent(p.new));
try{await new Promise((resolve,reject)=>{const timer=setTimeout(()=>reject(Error('Subscription timeout')),20000);channel.subscribe((s,e)=>{console.log('Realtime subscription:',s,e?.message||'');if(s==='SUBSCRIBED'){clearTimeout(timer);resolve()}else if(s==='CHANNEL_ERROR'||s==='TIMED_OUT'){clearTimeout(timer);reject(Error(s))}})});
let readyTimer;await Promise.race([ready,new Promise((_,reject)=>{readyTimer=setTimeout(()=>reject(Error('Postgres changes readiness timeout')),45000)})]).finally(()=>clearTimeout(readyTimer));
ok(await a.from('qa_workspace').update({quantity:8,revision:1}).eq('id','main').select().single());
let timer;const received=await Promise.race([event,new Promise((_,reject)=>{timer=setTimeout(()=>reject(Error('Realtime timeout')),20000)})]).finally(()=>clearTimeout(timer));assert.equal(received.quantity,8);assert.equal(received.revision,1);assert.equal(ok(await b.from('qa_workspace').select('*').single()).quantity,8);
console.log('PASS local Supabase Auth two independent users, outsider RLS, committed Realtime event and readback');
}finally{await b.removeChannel(channel);await Promise.all([a,b,outsider].map(c=>c.auth.signOut()))}})().catch(e=>{console.error(e);process.exitCode=1});
