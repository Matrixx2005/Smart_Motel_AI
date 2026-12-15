import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { test } from 'node:test';
import assert from 'node:assert/strict';

// Reuse only the synthetic schema/seed from the existing request tests.
const requestTest = (await readFile(new URL('./tenant_requests_v2.test.mjs', import.meta.url), 'utf8')).replaceAll('\r\n','\n');
const seed = requestTest.slice(requestTest.indexOf('await db.exec(`') + 'await db.exec(`'.length, requestTest.indexOf('`);\nawait db.exec(migration);'));
const id=(n)=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const p1=id(1),p2=id(2),r1=id(11),r2=id(12),c1=id(21),c2=id(22),t1=id(31),t2=id(32),u1=id(41),u2=id(42),staff=id(43);
const a1=id(51), a2=id(52);
const db=new PGlite();
// Template substitution is limited to known UUID fixture variable names.
const vars={p1,p2,r1,r2,c1,c2,t1,t2,u1,u2,staff};
await db.exec(seed.replace(/\$\{id\((\d+)\)\}/g,(_,n)=>id(Number(n)))
  .replace(/\$\{(\w+)\}/g,(_,name)=>vars[name]));
await db.exec(await readFile(new URL('../../database/tenant_requests_v2.sql',import.meta.url),'utf8'));
await db.exec(`
create table auth.users(id uuid primary key,phone text,raw_app_meta_data jsonb);
insert into auth.users values('${u1}',null,'{}'),('${u2}',null,'{}'),('${staff}',null,'{}'),
 ('${a1}','84900000001','{"tenant_account":true}'),('${a2}','84900000002','{"tenant_account":true}');
alter table properties add column name text default 'Nha',add column address text,add column contact_phone text,
 add column tenant_portal_show_billing boolean default true;
alter table contracts add column start_date date default '2026-01-01',add column end_date date,
 add column monthly_rent bigint default 1000,add column deposit_amount bigint default 0,
 add column deposit_status text default 'held',add column created_at timestamptz default now();
alter table contract_tenants add column is_representative boolean default true;
create table invoices(id uuid,contract_id uuid,period_month date,issue_date date,due_date date,
 subtotal bigint,previous_balance bigint,total bigint,paid_amount bigint,status text);
create table invoice_items(invoice_id uuid,item_type text,description text,quantity numeric,unit_price bigint,amount bigint);
create table payments(contract_id uuid,kind text,amount bigint,method text,paid_at timestamptz);
create table meter_readings(room_id uuid,meter_type text,period_month date,reading_value numeric);
create table property_services(id uuid,name text,billing_type text,unit_price bigint,is_active boolean);
create table contract_services(contract_id uuid,service_id uuid,quantity numeric);
create table push_subscriptions(id uuid default gen_random_uuid(),contract_id uuid,property_id uuid,
 endpoint text unique,p256dh text,auth_key text);
create function tenant_portal_lookup(text,text) returns jsonb language sql security definer as $$ select '{}'::jsonb $$;
create function tenant_portal_subscribe_push(text,text,text,text,text) returns jsonb language sql security definer as $$ select '{}'::jsonb $$;
grant execute on function tenant_portal_lookup(text,text),tenant_portal_subscribe_push(text,text,text,text,text) to anon,authenticated;
`);
const migration=await readFile(new URL('../../database/tenant_accounts.sql',import.meta.url),'utf8');
await db.exec(migration);
async function as(role,user,sql,args=[]){
 await db.exec(`set role ${role}`);
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
async function rpc(role,user,name,args=[]){
 return (await as(role,user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as value`,args)).rows[0].value;
}
async function bind(actor,contract,tenant,user,phone){return rpc('service_role',null,'tenant_account_bind',[actor,contract,tenant,user,phone]);}

await test('phone/password tenant account authorization, actual PostgreSQL',async(t)=>{
 await t.test('migration can run twice',async()=>{await db.exec(migration);});
 await t.test('normalize local and international mobile numbers; reject invalid identities',async()=>{
  for(const phone of ['0900000001','+84 900 000 001','84900000001']) assert.equal(await rpc('authenticated',u1,'normalize_tenant_phone',[phone]),'84900000001');
  assert.equal(await rpc('authenticated',u1,'normalize_tenant_phone',['abc0900000001']),null);
 });
 await t.test('only correct owner/manager can prepare a grant; staff and tenant cannot',async()=>{
  assert.equal((await rpc('authenticated',u1,'tenant_account_target',[c1,t1,false])).phone,'84900000001');
  for(const user of [u2,staff,a1]) await assert.rejects(rpc('authenticated',user,'tenant_account_target',[c1,t1,false]),/quyền/);
  await assert.rejects(rpc('authenticated',u1,'tenant_account_target',[c1,t2,false]),/SĐT/);
  await assert.rejects(bind(u2,c1,t1,a1,'84900000001'),/quyền/);
  await assert.rejects(rpc('authenticated',u1,'tenant_account_bind',[u1,c1,t1,a1,'84900000001']),/permission denied/);
 });
 await t.test('grant binds exact Auth account and exact contract; wrong phone denied',async()=>{
  await assert.rejects(bind(u1,c1,t1,a2,'84900000002'),/thay đổi/);
  await bind(u1,c1,t1,a1,'84900000001'); await bind(u2,c2,t2,a2,'84900000002');
  assert.equal((await rpc('authenticated',a1,'tenant_my_contracts')).length,1);
  assert.equal((await rpc('authenticated',a1,'tenant_my_contracts'))[0].contract_id,c1);
  assert.equal(await rpc('authenticated',a1,'tenant_can_access',[c2]),false);
  await assert.rejects(as('authenticated',a1,'select * from tenant_login_grants'),/permission denied/);
 });
 await t.test('lookup is isolated with identical room codes across owners, including invoice data',async()=>{
  await db.query('insert into invoices values($1,$2,current_date,current_date,current_date,1000,0,1000,0,\'issued\')',[id(101),c1]);
  const data=await rpc('authenticated',a1,'tenant_account_lookup',[c1]);
  assert.equal(data.contract.id,c1);assert.equal(data.invoices.length,1);
  assert.equal(data.tenants[0].full_name,'Người A');
  await assert.rejects(rpc('authenticated',a1,'tenant_account_lookup',[c2]),/quyền/);
  assert.equal((await rpc('authenticated',a2,'tenant_account_lookup',[c2])).invoices.length,0);
 });
 await t.test('anonymous and old room/phone entry points cannot bypass login',async()=>{
  for(const role of ['anon','authenticated']) {
   await assert.rejects(rpc(role,role==='anon'?null:a1,'tenant_portal_lookup',['P1','0900000002']),/permission denied/);
   await assert.rejects(rpc(role,role==='anon'?null:a1,'tenant_portal_subscribe_push',['P1','0900000001','https://push','key','auth']),/permission denied/);
  }
  await assert.rejects(rpc('anon',null,'tenant_my_contracts'),/permission denied/);
  await assert.rejects(rpc('anon',null,'tenant_account_lookup',[c1]),/permission denied/);
 });
 await t.test('forged contract, room and phone cannot read history, upload or sign evidence',async()=>{
  const args=[c2,'P1','0900000002'];
  await assert.rejects(rpc('authenticated',a1,'tenant_portal_request_history',[...args,0,10]),/quyền/);
  await assert.rejects(rpc('authenticated',a1,'tenant_portal_begin_request',[...args,randomUUID(),['jpg']]),/quyền/);
  await assert.rejects(rpc('authenticated',a1,'tenant_request_verified_photo_paths',[...args,['legacy.jpg']]),/quyền/);
  await assert.rejects(rpc('anon',null,'tenant_portal_begin_request',[c1,'P1','0900000001',randomUUID(),[]]),/permission denied/);
  assert.ok(await rpc('authenticated',a1,'tenant_portal_request_history',[c1,'P1','0900000001',0,10]));
  const batch=await rpc('authenticated',a1,'tenant_portal_begin_request',[c1,'P1','0900000001',randomUUID(),['jpg']]);
  assert.equal(await rpc('authenticated',a1,'tenant_request_can_upload',[batch.photo_paths[0]]),true);
  assert.equal(await rpc('authenticated',a2,'tenant_request_can_upload',[batch.photo_paths[0]]),false);
 });
 await t.test('revocation takes effect for an already signed-in user; restoring grant works',async()=>{
  await rpc('authenticated',a1,'tenant_account_subscribe_push',[c1,'https://push.example/a1','key','auth']);
  assert.equal((await as('service_role',null,'select * from tenant_push_recipients($1)',[c1])).rows[0].contract_id,c1);
  await rpc('authenticated',u1,'tenant_account_revoke',[c1,t1]);
  assert.deepEqual(await rpc('authenticated',a1,'tenant_my_contracts'),[]);
  await assert.rejects(rpc('authenticated',a1,'tenant_account_lookup',[c1]),/quyền/);
  await assert.rejects(rpc('authenticated',a1,'tenant_account_subscribe_push',[c1,'https://push','key','auth']),/quyền/);
  assert.equal((await as('service_role',null,'select * from tenant_push_recipients($1)',[c1])).rows.length,0);
  await bind(u1,c1,t1,a1,'84900000001');assert.equal(await rpc('authenticated',a1,'tenant_can_access',[c1]),true);
 });
 await t.test('ended, moved out, future occupant and deleted properties lose access',async()=>{
  await rpc('authenticated',a1,'tenant_account_subscribe_push',[c1,'https://push.example/a1','key','auth']);
  for(const [off,on] of [
   ["update contracts set status='ended' where id=$1","update contracts set status='active' where id=$1"],
   ["update contract_tenants set moved_out_at=current_date where contract_id=$1","update contract_tenants set moved_out_at=null where contract_id=$1"],
   ["update contract_tenants set moved_in_at=current_date+1 where contract_id=$1","update contract_tenants set moved_in_at=null where contract_id=$1"],
  ]) {await db.query(off,[c1]);assert.equal(await rpc('authenticated',a1,'tenant_can_access',[c1]),false);
    assert.equal((await as('service_role',null,'select * from tenant_push_recipients($1)',[c1])).rows.length,0);
    await db.query(on,[c1]);}
  await db.query('update properties set deleted_at=now() where id=$1',[p1]);
  assert.equal(await rpc('authenticated',a1,'tenant_can_access',[c1]),false);
  await db.query('update properties set deleted_at=null where id=$1',[p1]);
 });
 await t.test('phone changes never silently transfer existing account access',async()=>{
  await db.query("update tenants set phone='0900000002' where id=$1",[t1]);
  assert.equal(await rpc('authenticated',a2,'tenant_can_access',[c1]),false);
  await db.query("update tenants set phone='0900000001' where id=$1",[t1]);
 });
 await t.test('shared phone account: extra contract works; other landlord cannot reset its password',async()=>{
  await db.query("update tenants set phone='0900000001' where id=$1",[t2]);
  await bind(u2,c2,t2,a1,'84900000001');
  assert.equal((await rpc('authenticated',a1,'tenant_my_contracts')).length,2);
  await assert.rejects(rpc('authenticated',u1,'tenant_account_target',[c1,t1,true]),/đặt lại/);
  await assert.rejects(rpc('authenticated',u2,'tenant_account_target',[c2,t2,true]),/đặt lại/);
  await rpc('authenticated',u2,'tenant_account_revoke',[c2,t2]);
  assert.equal((await rpc('authenticated',u1,'tenant_account_target',[c1,t1,true])).user_id,a1);
 });
});
await db.close();
