import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';

const db=new PGlite();
const id=n=>`10000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),staff=id(3),property=id(10),room=id(11),contract=id(12),tenant=id(13);
const sql=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
await db.exec(`create role anon; create role authenticated; create schema auth;
  create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
  create table auth.users(id uuid primary key,email text,raw_user_meta_data jsonb default '{}',raw_app_meta_data jsonb default '{}');
  grant usage on schema public,auth to anon,authenticated;
  grant execute on function auth.uid() to anon,authenticated;`);
await db.exec((await sql('supabase_migration.sql')).replace('create extension if not exists "pgcrypto";',''));
for(const name of ['rls_policies_part2.sql','rls_fix_part3.sql','billing_setup.sql','invoice_previous_balance.sql','deposit_refund_sync.sql','contracts_room_sync.sql'])await db.exec(await sql(name));
await db.exec(`grant select,insert,update,delete on all tables in schema public to authenticated;
 grant usage,select on all sequences in schema public to authenticated;
 insert into auth.users(id,email) values('${owner}','owner@example.invalid'),('${other}','other@example.invalid'),('${staff}','staff@example.invalid');`);
// The auth trigger creates public user profiles.
await db.exec(`insert into properties(id,name,owner_id,water_billing_method,water_flat_price) values('${property}','Nhà A','${owner}','flat_per_room',0);
 insert into property_members(property_id,user_id,role) values('${property}','${owner}','owner'),('${property}','${staff}','staff');
 insert into rooms(id,property_id,code) values('${room}','${property}','P1');
 insert into tenants(id,owner_id,full_name) values('${tenant}','${owner}','Người A');
 insert into contracts(id,room_id,start_date,monthly_rent,deposit_amount) values('${contract}','${room}','2020-01-01',1000000,1000000);
 insert into contract_tenants(contract_id,tenant_id,moved_in_at) values('${contract}','${tenant}','2020-01-01');
 insert into property_rates(property_id,meter_type,unit_price,effective_from) values('${property}','electricity',3000,'2020-01-01');
 insert into meter_readings(room_id,meter_type,period_month,reading_value) values
 ('${room}','electricity','2025-12-01',100),('${room}','electricity','2026-01-01',100),
 ('${room}','electricity','2026-02-01',100),('${room}','electricity','2026-03-01',100);`);
const release=await sql('release_finance.sql');
await db.exec(release);
async function as(user,query,args=[]){
  await db.exec('set role authenticated');
  try{await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);return await db.query(query,args);}
  finally{await db.exec('reset role');}
}
async function generate(period='2026-01-01',user=owner,c=contract){
 return (await as(user,'select generate_invoice_for_period($1,$2) as result',[c,period])).rows[0].result;
}
async function invoice(i){return (await db.query('select * from invoices where id=$1',[i])).rows[0];}
async function pay(i,amount,user=owner,c=contract){return as(user,"insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',$3) returning id",[c,i,amount]);}
async function reset(){
 await db.query("select set_config('request.jwt.claim.sub',$1,false)",[owner]);
 await db.exec(`alter table meter_readings disable trigger trg_meter_guard_release;truncate payments,invoice_items,invoices cascade;
 update contracts set status='active',ended_at=null,start_date='2020-01-01',monthly_rent=1000000 where id='${contract}';
 update properties set water_billing_method='flat_per_room',water_flat_price=0 where id='${property}';
 update meter_readings set reading_value=100; delete from property_rates where effective_from>'2020-01-01';alter table meter_readings enable trigger trg_meter_guard_release;`);
}
await test('release finance PostgreSQL integration',async t=>{
 const scenario=async(name,fn)=>t.test(name,async()=>{await reset();await fn();});
 await scenario('repeatable migration and atomic property/contract creation',async()=>{
  await db.exec(release);
  const p=(await as(owner,"select (create_property_with_owner('Nhà B',null,1,10)).id as id")).rows[0].id;
  assert.equal((await db.query('select role from property_members where property_id=$1',[p])).rows[0].role,'owner');
  await assert.rejects(as(owner,'select create_contract_with_tenant($1,$2,$3,$4,$5,$6,$7)',[room,tenant,'2026-01-01',null,1,0,1]),/duplicate key/);
  assert.equal((await db.query('select count(*)::int n from contracts where room_id=$1',[room])).rows[0].n,1);
 });
 await scenario('three unpaid periods contain each charge exactly once',async()=>{
  const a=await generate(),b=await generate('2026-02-01'),c=await generate('2026-03-01');
  assert.equal(Number((await invoice(a.invoice_id)).total),1000000);
  assert.equal(Number((await invoice(b.invoice_id)).total),1000000);
  assert.equal(Number((await invoice(c.invoice_id)).total),1000000);
  assert.equal(Number((await invoice(c.invoice_id)).previous_balance),2000000);
  assert.equal(Number((await db.query('select sum(total-paid_amount) as n from invoices')).rows[0].n),3000000);
  await pay(a.invoice_id,400000);await pay(c.invoice_id,1000000);
  assert.equal(Number((await db.query('select sum(total-paid_amount) as n from invoices')).rows[0].n),1600000);
  assert.equal((await invoice(a.invoice_id)).status,'partially_paid');
 });
 await scenario('billing settings use an explicit month and roll back invalid updates',async()=>{
  const update=(price,user=owner)=>as(user,"select save_billing_settings($1,'flat_per_room',null,10000,'2026-01-01',$2,null)",[property,price]);
  await assert.rejects(update(-1),/Giá phải/);
  assert.equal(Number((await db.query('select water_flat_price from properties where id=$1',[property])).rows[0].water_flat_price),0);
  await assert.rejects(update(5000,other),/quyền/);
  await update(5000);
  const rate=await db.query("select unit_price from property_rates where property_id=$1 and effective_from='2026-01-01'",[property]);
  assert.equal(Number(rate.rows[0].unit_price),5000);
 });
 await scenario('historical electricity rate is selected for billing period and retry is idempotent',async()=>{
  await db.exec(`insert into property_rates(property_id,meter_type,unit_price,effective_from) values('${property}','electricity',9000,'2026-02-01');
    alter table meter_readings disable trigger trg_meter_guard_release;update meter_readings set reading_value=110 where period_month>='2026-01-01';alter table meter_readings enable trigger trg_meter_guard_release`);
  const a=await generate();assert.equal(Number((await invoice(a.invoice_id)).total),1030000);
  assert.deepEqual(await generate(),{invoice_id:a.invoice_id,already_exists:true});
  assert.equal((await db.query('select count(*)::int n from invoices')).rows[0].n,1);
 });
 await scenario('missing meters and decreasing readings roll back the WHOLE invoice',async()=>{
  await db.exec("alter table meter_readings disable trigger trg_meter_guard_release;update meter_readings set reading_value=99 where period_month='2026-01-01';alter table meter_readings enable trigger trg_meter_guard_release");
  await assert.rejects(generate(),/Chỉ số/);
  assert.equal((await db.query('select count(*)::int n from invoices')).rows[0].n,0);
  await assert.rejects(generate('2026-04-01'),/Thiếu chỉ số/);
  assert.equal((await db.query('select count(*)::int n from invoice_items')).rows[0].n,0);
 });
 await scenario('period validation, occupancy and access checks are enforced by database',async()=>{
  await assert.rejects(generate('2026-01-02'),/Kỳ hóa đơn/);
  await assert.rejects(generate('2026-01-01',other),/quyền/);
  await assert.rejects(generate('2026-01-01',staff),/quyền/);
  await db.exec(`update contracts set start_date='2026-03-01' where id='${contract}'`);
  await assert.rejects(generate(),/không có hiệu lực/);
  await db.exec(`update contracts set start_date='2020-01-01',status='ended',ended_at='2026-02-15' where id='${contract}'`);
  await generate();await assert.rejects(generate('2026-03-01'),/không có hiệu lực/);
 });
 await scenario('payments enforce balance, contract identity, staff recalculation and audit history',async()=>{
  const a=await generate();await pay(a.invoice_id,700000,staff);
  assert.equal(Number((await invoice(a.invoice_id)).paid_amount),700000);
  await assert.rejects(pay(a.invoice_id,400000),/vượt quá/);
  await assert.rejects(pay(a.invoice_id,1,other),/quyền|row-level/);
  await assert.rejects(pay(a.invoice_id,1,owner,id(999)),/hợp đồng/);
  const p=(await pay(a.invoice_id,300000)).rows[0].id;
  assert.equal((await invoice(a.invoice_id)).status,'paid');
  await as(owner,'delete from payments where id=$1',[p]);
  assert.equal((await invoice(a.invoice_id)).status,'partially_paid');
  const audit=await db.query("select action from audit_logs where table_name='payments' and record_id=$1 order by id",[p]);
  assert.deepEqual(audit.rows.map(r=>r.action),['insert','delete']);
  await assert.rejects(as(owner,'delete from audit_logs'),/permission denied/);
 });
 await scenario('refunds cannot exceed the remaining deposit or be recorded by staff',async()=>{
  const refund=(n,u=owner)=>as(u,"insert into payments(contract_id,kind,amount) values($1,'deposit_refund',$2)",[contract,n]);
  await refund(600000);await assert.rejects(refund(500000),/vượt quá/);
  await assert.rejects(refund(1,staff),/hoàn cọc/);
  await refund(400000);
  assert.equal((await db.query('select deposit_status from contracts where id=$1',[contract])).rows[0].deposit_status,'refunded');
 });
 await scenario('financial summary includes more than 1000 invoices and enforces property scope',async()=>{
  await db.exec(`insert into invoices(contract_id,room_id,period_month,subtotal,total,status)
    select '${contract}','${room}',d::date,1000,1000,'issued' from generate_series('1900-01-01'::date,'1983-06-01'::date,'1 month') d`);
  const periods=JSON.stringify([{month:'2026-01-01',start:'2026-01-01T00:00:00Z',end:'2026-02-01T00:00:00Z'}]);
  const summary=(await as(owner,'select billing_financial_summary($1,$2::jsonb) result',[property,periods])).rows[0].result;
  assert.equal(summary.outstanding_debt,1002000);assert.equal(summary.series[0].amount,0);
  await assert.rejects(as(other,'select billing_financial_summary($1,$2::jsonb)',[property,periods]),/quyền/);
 });
 await scenario('same payment identity retries return one receipt; changed payload is rejected',async()=>{
  const a=await generate();const requestId=id(800);
  const record=(amount=200000)=>as(owner,"select record_payment_once($1,$2,$3,'invoice',$4,'cash','2026-01-20T12:00:00Z',null) receipt",[requestId,contract,a.invoice_id,amount]);
  const first=(await record()).rows[0].receipt;
  assert.equal((await record()).rows[0].receipt,first);
  assert.equal(Number((await invoice(a.invoice_id)).paid_amount),200000);
  await assert.rejects(record(300000),/nội dung khác/);
  assert.equal((await db.query('select count(*)::int n from payments')).rows[0].n,1);
 });
 await scenario('meter boundaries reject invalid edits and preserve issued invoice evidence',async()=>{
  await assert.rejects(as(owner,"update meter_readings set reading_value=-1 where room_id=$1 and period_month='2026-01-01'",[room]),/không âm/);
  await assert.rejects(as(owner,"update meter_readings set reading_value=101 where room_id=$1 and period_month='2026-01-01'",[room]),/thứ tự/);
  await generate();
  await assert.rejects(as(owner,"update meter_readings set reading_value=99 where room_id=$1 and period_month='2025-12-01'",[room]),/hóa đơn phát hành/);
 });
 await scenario('legacy over-allocated payments abort upgrade without silently rewriting money',async()=>{
  const a=await generate();
  await db.exec('alter table payments disable trigger trg_payments_guard_finance;alter table invoices disable trigger trg_invoice_identity_release');
  await db.query("insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',2000000)",[contract,a.invoice_id]);
  await db.exec('alter table payments enable trigger trg_payments_guard_finance;alter table invoices enable trigger trg_invoice_identity_release');
  await assert.rejects(db.exec(release),/RECONCILIATION_REQUIRED/);
  await db.exec('rollback');
  assert.equal(Number((await invoice(a.invoice_id)).paid_amount),2000000);
 });
});
await db.close();
