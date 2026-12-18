import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),staff=id(4);
const p1=id(11),r1=id(21),r2=id(22),r3=id(23),c1=id(31),c2=id(32),t1=id(41),t2=id(42);
await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
create schema auth;create schema storage;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table auth.users(id uuid primary key,email text,phone text,raw_user_meta_data jsonb default '{}',raw_app_meta_data jsonb default '{}');
create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb,unique(bucket_id,name));
alter table storage.objects enable row level security;
create function storage.foldername(text) returns text[] language sql as $$select (string_to_array($1,'/'))[1:array_length(string_to_array($1,'/'),1)-1]$$;
grant usage on schema public,auth,storage to anon,authenticated,service_role;`);
const manifest=JSON.parse(await read('migration_manifest.json'));
for(const file of manifest.fresh_install) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
await db.exec(`insert into auth.users(id) values('${owner}'),('${other}'),('${staff}');
insert into properties(id,name,owner_id,water_billing_method,water_flat_price) values('${p1}','House','${owner}','flat_per_room',0);
insert into property_members(property_id,user_id,role) values('${p1}','${owner}','owner'),('${p1}','${staff}','staff');
insert into rooms(id,property_id,code,floor) values('${r1}','${p1}','A1',1),('${r2}','${p1}','A2',1),('${r3}','${p1}','A3',2);
insert into tenants(id,owner_id,full_name) values('${t1}','${owner}','Binh'),('${t2}','${owner}','Lan');
insert into contracts(id,room_id,start_date,monthly_rent,deposit_amount,status) values
 ('${c1}','${r1}','2026-01-01',1000,0,'active'),('${c2}','${r2}','2026-01-01',1000,0,'active');
insert into contract_tenants(contract_id,tenant_id,is_representative,moved_in_at) values('${c1}','${t1}',true,'2026-01-01'),('${c2}','${t2}',true,'2026-01-01');
insert into property_rates(property_id,meter_type,unit_price,effective_from) values('${p1}','electricity',3000,'2026-01-01');`);
async function as(user,sql,args=[]){
 await db.exec('set role authenticated');
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
const rpc=async(user,name,args=[])=>(await as(user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as v`,args)).rows[0].v;
const save=(room,period,value,start=null,user=staff,type='electricity')=>as(user,
 `insert into meter_readings(room_id,meter_type,period_month,reading_value,start_value) values($1,$2,$3,$4,$5)
  on conflict(room_id,meter_type,period_month) do update set reading_value=excluded.reading_value,start_value=excluded.start_value`,[room,type,period,value,start]);
const electricity=async invoice=>(await db.query("select description,quantity::float q from invoice_items where invoice_id=$1 and item_type='electricity'",[invoice])).rows[0];

await test('a skipped month still chains the last reading as the next start',async()=>{
 await save(r1,'2026-07-01',100);
 await save(r1,'2026-09-01',150);
 await assert.rejects(save(r1,'2026-10-01',140),/thứ tự/);
 const sheet=await rpc(owner,'meter_entry_sheet',[p1,'2026-09-01']);
 const a1=sheet.find(r=>r.room_code==='A1').meters.find(m=>m.meter_type==='electricity');
 assert.equal(Number(a1.previous_value),100);
 assert.equal(a1.previous_period,'2026-07-01');
 assert.equal(Number(a1.current_value),150);
 const inv=await rpc(owner,'generate_invoice_for_period',[c1,'2026-09-01']);
 const line=await electricity(inv.invoice_id);
 assert.equal(line.q,50);
 assert.match(line.description,/100\.00 → 150\.00/);
});

await test('first month needs a manual start; meter replacement resets the chain',async()=>{
 await save(r2,'2026-09-01',30);
 await assert.rejects(rpc(owner,'generate_invoice_for_period',[c2,'2026-09-01']),/đầu kỳ/);
 assert.equal((await db.query('select count(*)::int n from invoices where contract_id=$1',[c2])).rows[0].n,0);
 await assert.rejects(save(r2,'2026-09-01',30,40),/số đầu/);
 await save(r2,'2026-09-01',30,10);
 const inv=await rpc(owner,'generate_invoice_for_period',[c2,'2026-09-01']);
 assert.equal((await electricity(inv.invoice_id)).q,20);
 // Issued evidence is frozen, including the manual start.
 await assert.rejects(save(r2,'2026-09-01',30,12),/hóa đơn phát hành/);
 // New meter installed in October: lower reading only with an explicit start.
 await assert.rejects(save(r2,'2026-10-01',5),/thứ tự/);
 await save(r2,'2026-10-01',5,0);
 const report=await rpc(staff,'meter_usage_report',[p1,'2026-09-01','2026-10-01']);
 const oct=report.find(r=>r.room_code==='A2'&&r.period_month==='2026-10-01');
 assert.equal(Number(oct.start_value),0);
 assert.equal(Number(oct.consumption),5);
 assert.equal(Number(oct.amount),15000);
 const sep=report.find(r=>r.room_code==='A1'&&r.period_month==='2026-09-01');
 assert.equal(Number(sep.consumption),50);
 assert.equal(Number(sep.amount),150000);
 assert.equal(report.some(r=>r.period_month==='2026-07-01'),false);
});

await test('sheets and reports are limited to members and sane ranges',async()=>{
 await assert.rejects(rpc(other,'meter_entry_sheet',[p1,'2026-09-01']),/quyền/);
 await assert.rejects(rpc(other,'meter_usage_report',[p1,'2026-01-01','2026-02-01']),/quyền/);
 await assert.rejects(rpc(owner,'meter_usage_report',[p1,'2024-01-01','2026-01-01']),/24 tháng/);
 await assert.rejects(rpc(owner,'meter_entry_sheet',[p1,'2026-09-02']),/đầu tháng/);
 const sheet=await rpc(owner,'meter_entry_sheet',[p1,'2026-11-01']);
 // Rooms without a contract and without readings are not listed.
 assert.deepEqual(sheet.map(r=>r.room_code),['A1','A2']);
 assert.equal(sheet.find(r=>r.room_code==='A2').locked,false);
 assert.equal((await rpc(owner,'meter_entry_sheet',[p1,'2026-09-01'])).find(r=>r.room_code==='A1').locked,true);
});
