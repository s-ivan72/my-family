import {PGlite} from '@electric-sql/pglite';
import fs from 'fs';
const db=new PGlite();
await db.exec(`
create role anon nologin; create role authenticated nologin;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create publication supabase_realtime;
grant usage on schema public to anon, authenticated; grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
`);
const sql=fs.readFileSync('../schema.sql','utf8');
await db.exec(sql); await db.exec(sql);
console.log('schema applied twice OK');
const A='11111111-1111-1111-1111-111111111111',B='22222222-2222-2222-2222-222222222222',C='33333333-3333-3333-3333-333333333333';
async function as(u,q,p=[]){ await db.exec("reset role"); await db.query("select set_config('request.jwt.claim.sub',$1,false)",[u||'']); await db.exec("set role "+(u?'authenticated':'anon')); return db.query(q,p);}
async function tryq(name,u,q,p){ try{const r=await as(u,q,p); console.log('OK  ',name,JSON.stringify(r.rows).slice(0,160));return r.rows}catch(e){console.log('ERR ',name,'->',e.message);return null}}
let f=(await tryq('A create',A,"select public.create_family($1,$2) as r",['Тест','Иван']))[0].r;
await tryq('anon create',null,"select public.create_family('x','y')");
await tryq('C join bad code',C,"select public.join_family('ZZZZZZ','Чужой')");
await tryq('C sees families (expect [])',C,"select id from families");
await tryq('B join (lowercase code)',B,"select public.join_family($1,$2) as r",[f.invite_code.toLowerCase(),'Елена']);
await tryq('A send msg',A,"insert into messages(id,family_id,sender_name,body) values (gen_random_uuid(),$1,'Иван','привет')",[f.family_id]);
await tryq('B send msg',B,"insert into messages(family_id,sender_name,body,kind) values ($1,'Елена','здравствуй','sos')",[f.family_id]);
await tryq('C send msg (expect deny)',C,"insert into messages(family_id,sender_name,body) values ($1,'X','хак')",[f.family_id]);
await tryq('B spoof user_id (expect deny)',B,"insert into messages(family_id,user_id,sender_name,body) values ($1,$2,'X','подделка')",[f.family_id,A]);
await tryq('B reads messages',B,"select sender_name,body,kind from messages order by created_at");
await tryq('C reads messages (expect [])',C,"select * from messages");
await tryq('B upsert location',B,"insert into locations(family_id,user_id,lat,lng,battery) values ($1,$2,56.01,92.89,80) on conflict (family_id,user_id) do update set lat=excluded.lat, updated_at=now()",[f.family_id,B]);
await tryq('B upsert location again',B,"insert into locations(family_id,user_id,lat,lng,battery) values ($1,$2,56.02,92.89,79) on conflict (family_id,user_id) do update set lat=excluded.lat, updated_at=now()",[f.family_id,B]);
await tryq('A reads members',A,"select display_name from family_members order by display_name");
await tryq('A reads locations',A,"select user_id,lat from locations");
await tryq('C reads locations (expect [])',C,"select * from locations");
await tryq('B update A location (expect 0 rows)',B,"update locations set lat=0 where user_id=$1 returning *",[A]);
await tryq('C direct insert family (expect deny)',C,"insert into families(name,invite_code) values ('x','HACK11')");
await tryq('C direct insert member (expect deny)',C,"insert into family_members(family_id,user_id,display_name) values ($1,$2,'x')",[f.family_id,C]);
await tryq('B delete message (expect deny)',B,"delete from messages returning id");
await tryq('B leave',B,"select public.leave_family($1)",[f.family_id]);
await tryq('B reads messages after leave (expect [])',B,"select * from messages");
