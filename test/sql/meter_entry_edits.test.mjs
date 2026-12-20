import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),manager=id(3),staff=id(4);
const p1=id(11),r1=id(21),r2=id(22),c1=id(31),c2=id(32),t1=id(41),t2=id(42);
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
assert.ok(manifest.fresh_install.includes('meter_entry_edits.sql'));
for(const file of manifest.fresh_install) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
// Re-running the migration must be harmless.
await db.exec(await read('meter_entry_edits.sql'));
await db.exec(`insert into auth.users(id) values('${owner}'),('${other}'),('${manager}'),('${staff}');
insert into properties(id,name,owner_id,water_billing_method,water_flat_price) values('${p1}','House','${owner}','flat_per_room',0);
insert into property_members(property_id,user_id,role) values('${p1}','${owner}','owner'),('${p1}','${manager}','manager'),('${p1}','${staff}','staff');
insert into rooms(id,property_id,code,floor) values('${r1}','${p1}','A1',1),('${r2}','${p1}','A2',1);
insert into tenants(id,owner_id,full_name) values('${t1}','${owner}','Binh'),('${t2}','${owner}','Lan');
insert into contracts(id,room_id,start_date,monthly_rent,deposit_amount,status) values
 ('${c1}','${r1}','2026-01-01',1000,0,'active'),('${c2}','${r2}','2026-01-01',1000,0,'active');
insert into contract_tenants(contract_id,tenant_id,is_representative,moved_in_at) values('${c1}','${t1}',true,'2026-01-01'),('${c2}','${t2}',true,'2026-01-01');
insert into property_rates(property_id,meter_type,unit_price,effective_from) values('${p1}','electricity',10,'2026-01-01');`);
async function as(user,sql,args=[]){
 await db.exec('set role authenticated');
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
const rpc=async(user,name,args=[])=>(await as(user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as v`,args)).rows[0].v;
const save=(room,period,value,start=null,user=staff)=>as(user,
 `insert into meter_readings(room_id,meter_type,period_month,reading_value,start_value) values($1,'electricity',$2,$3,$4)
  on conflict(room_id,meter_type,period_month) do update set reading_value=excluded.reading_value,start_value=excluded.start_value`,[room,period,value,start]);
const correct=(user,room,period,end,start,reason,apply=true)=>rpc(user,'correct_meter_reading',[room,'electricity',period,end,start,reason,apply]);
const reading=async(room,period)=>(await db.query("select reading_value::float v,start_value::float s from meter_readings where room_id=$1 and meter_type='electricity' and period_month=$2",[room,period])).rows[0];
const cell=async(user,period,room)=>(await rpc(user,'meter_entry_sheet',[p1,period])).find(r=>r.room_code===room).meters.find(m=>m.meter_type==='electricity');

await test('any member edits a saved reading with a reason; the sheet marks it edited',async()=>{
 await save(r1,'2026-08-01',100,90);
 await save(r1,'2026-09-01',150);
 // Last month's end still becomes this month's start.
 assert.equal(Number((await cell(staff,'2026-09-01','A1')).previous_value),100);
 await assert.rejects(correct(staff,r1,'2026-08-01',110,90,''),/lý do/);
 const done=await correct(staff,r1,'2026-08-01',110,90,'Đọc sai đồng hồ');
 assert.deepEqual(done.invoices,[]);
 assert.deepEqual(await reading(r1,'2026-08-01'),{v:110,s:90});
 const aug=await cell(manager,'2026-08-01','A1');
 assert.equal(aug.correction_count,1);
 assert.equal(aug.last_correction.reason,'Đọc sai đồng hồ');
 assert.equal(aug.last_correction.by,'Người quản lý');
 const sep=await cell(staff,'2026-09-01','A1');
 assert.equal(Number(sep.previous_value),110);
 assert.equal(sep.correction_count,0);
 assert.equal(sep.last_correction,null);
 // The start can be overridden; it is kept as a manual start.
 await correct(manager,r1,'2026-09-01',150,105,'Thay đồng hồ');
 assert.deepEqual(await reading(r1,'2026-09-01'),{v:150,s:105});
 // Setting it back to last month's end returns to the automatic chain.
 await correct(manager,r1,'2026-09-01',150,110,'Bỏ số đầu nhập tay');
 assert.deepEqual(await reading(r1,'2026-09-01'),{v:150,s:null});
 assert.equal((await cell(owner,'2026-09-01','A1')).correction_count,2);
 await assert.rejects(rpc(other,'meter_entry_sheet',[p1,'2026-09-01']),/quyền/);
 await assert.rejects(correct(other,r1,'2026-08-01',111,90,'Lạ'),/quyền/);
});

await test('readings used by an issued invoice, directly or through the chain, need the owner',async()=>{
 const sep=(await rpc(owner,'generate_invoice_for_period',[c1,'2026-09-01'])).invoice_id;
 // August is not invoiced, but September's start chains from August's end.
 for(const user of [staff,manager]) {
  await assert.rejects(correct(user,r1,'2026-08-01',120,90,'Sửa',false),/chủ trọ/);
  await assert.rejects(correct(user,r1,'2026-09-01',160,null,'Sửa'),/chủ trọ/);
 }
 const preview=await correct(owner,r1,'2026-08-01',120,90,null,false);
 assert.deepEqual(preview.invoices.map(i=>[i.invoice_id,Number(i.new_quantity)]),[[sep,30]]);
 await correct(owner,r1,'2026-08-01',120,90,'Ghi nhầm');
 const q=(await db.query("select quantity::float q from invoice_items where invoice_id=$1 and item_type='electricity'",[sep])).rows[0].q;
 assert.equal(q,30);
 // A month whose next reading has its own start is free again for everyone.
 await save(r2,'2026-08-01',20,0);
 await save(r2,'2026-09-01',5,0);
 await rpc(owner,'generate_invoice_for_period',[c2,'2026-09-01']);
 const free=await correct(staff,r2,'2026-08-01',25,0,'Ghi nhầm');
 assert.deepEqual(free.invoices,[]);
});
