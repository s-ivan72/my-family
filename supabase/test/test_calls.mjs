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
await db.exec(fs.readFileSync('../schema.sql','utf8'));
const sql=fs.readFileSync('../schema_calls.sql','utf8');
await db.exec(sql); await db.exec(sql);
console.log('schema + schema_calls applied (calls twice) OK');
const A='11111111-1111-1111-1111-111111111111',B='22222222-2222-2222-2222-222222222222',C='33333333-3333-3333-3333-333333333333';
let fails=0;
async function as(u,q,p=[]){ await db.exec("reset role"); await db.query("select set_config('request.jwt.claim.sub',$1,false)",[u||'']); await db.exec("set role "+(u?'authenticated':'anon')); return db.query(q,p);}
async function expectOk(name,u,q,p){ try{const r=await as(u,q,p); console.log('OK  ',name,JSON.stringify(r.rows).slice(0,100)); return r.rows}catch(e){console.log('FAIL',name,e.message);fails++;return null}}
async function expectErr(name,u,q,p){ try{await as(u,q,p); console.log('FAIL',name,'(ожидалась ошибка)');fails++}catch(e){console.log('OK  ',name,'-> отказ:',e.message.slice(0,60))}}
const f=(await expectOk('A create',A,"select public.create_family($1,$2) as r",['Тест','Иван']))[0].r;
await expectOk('B join',B,"select public.join_family($1,$2)",[f.invite_code,'Елена']);
await expectOk('C create other',C,"select public.create_family('Чужие','Вася')");
const fid=f.family_id, call='aaaaaaaa-0000-0000-0000-000000000001';
const ins="insert into public.call_signals(family_id,call_id,from_user,to_user,type,payload) values ($1,$2,$3,$4,$5,$6)";
await expectOk('A offer -> B',A,ins,[fid,call,A,B,'offer','{"sdp":"x"}']);
await expectErr('A подделывает from_user',A,ins,[fid,call,B,A,'offer','x']);
await expectErr('A звонит сам себе',A,ins,[fid,call,A,A,'offer','x']);
await expectErr('A звонит чужому (C не в семье)',A,ins,[fid,call,A,C,'offer','x']);
await expectErr('C шлёт в чужую семью',C,ins,[fid,call,C,B,'offer','x']);
await expectErr('плохой type',A,ins,[fid,call,A,B,'evil','x']);
await expectErr('anon не пишет',null,ins,[fid,call,A,B,'offer','x']);
let r=await expectOk('B видит offer',B,"select type from public.call_signals where to_user=$1",[B]); if(r?.length!==1){console.log('FAIL B count');fails++}
await expectOk('B answer',B,ins,[fid,call,B,A,'answer','{"sdp":"y"}']);
r=await expectOk('C не видит ничего',C,"select * from public.call_signals"); if(r?.length!==0){console.log('FAIL C sees');fails++}
r=await expectOk('A видит 2 (свой offer + answer)',A,"select type from public.call_signals"); if(r?.length!==2){console.log('FAIL A count');fails++}
await expectErr('B не может удалять',B,"delete from public.call_signals"); 
await expectOk('server_time',B,"select public.server_time() as t");
// cleanup trigger
await db.exec("reset role"); await db.exec("update public.call_signals set created_at = now() - interval '11 minutes'");
await expectOk('A новый сигнал (запускает очистку)',A,ins,[fid,call,A,B,'hangup','']);
await db.exec("reset role"); r=(await db.query("select count(*)::int c from public.call_signals")).rows;
if(r[0].c!==1){console.log('FAIL cleanup',r);fails++}else console.log('OK   очистка старых сигналов');
// voice
const msg='bbbbbbbb-0000-0000-0000-000000000001';
await expectOk('A voice clip',A,"insert into public.voice_clips(id,family_id,duration_ms,data) values ($1,$2,5000,'AAAA')",[msg,fid]);
await expectOk('A voice message',A,"insert into public.messages(id,family_id,sender_name,body,kind) values ($1,$2,'Иван','5000','voice')",[msg,fid]);
await expectErr('плохой kind',A,"insert into public.messages(family_id,sender_name,body,kind) values ($1,'x','y','zzz')",[fid]);
await expectOk('B читает clip',B,"select id,duration_ms from public.voice_clips");
r=await expectOk('C не видит clip',C,"select id from public.voice_clips"); if(r?.length!==0){console.log('FAIL C clip');fails++}
await expectErr('C шлёт clip в чужую семью',C,"insert into public.voice_clips(id,family_id,duration_ms,data) values (gen_random_uuid(),$1,1,'A')",[fid]);
await expectErr('слишком большой clip',A,"insert into public.voice_clips(id,family_id,duration_ms,data) values (gen_random_uuid(),$1,1,repeat('A',900001))",[fid]);
await expectErr('A не может править clip',A,"update public.voice_clips set data='B'");
console.log(fails? 'FAILED: '+fails : 'ALL PASSED');
process.exit(fails?1:0);
