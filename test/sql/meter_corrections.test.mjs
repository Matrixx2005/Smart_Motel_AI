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
assert.ok(manifest.fresh_install.includes('meter_corrections.sql'));
for(const file of manifest.fresh_install) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
// Re-running the migration (and the ones after it) must be harmless.
for(const file of manifest.fresh_install.slice(manifest.fresh_install.indexOf('meter_corrections.sql'))) {
 await db.exec(await read(file));
}
await db.exec(`insert into auth.users(id) values('${owner}'),('${other}'),('${manager}'),('${staff}');
insert into users(id,full_name) select id,'Chu Tro' from auth.users where id='${owner}' on conflict(id) do update set full_name=excluded.full_name;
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
const correct=(user,room,period,end,start,reason,apply)=>rpc(user,'correct_meter_reading',[room,'electricity',period,end,start,reason,apply]);
const line=async invoice=>(await db.query("select description,quantity::float q,amount::int a from invoice_items where invoice_id=$1 and item_type='electricity'",[invoice])).rows[0];
const invoice=async i=>(await db.query('select total::int,paid_amount::int paid,status::text from invoices where id=$1',[i])).rows[0];
const reading=async(room,period)=>(await db.query("select reading_value::float v,start_value::float s from meter_readings where room_id=$1 and meter_type='electricity' and period_month=$2",[room,period])).rows[0];

// A1: Sep 50 → 100 (manual start), Oct chained 100 → 150. Both invoiced.
await save(r1,'2026-09-01',100,50);
await save(r1,'2026-10-01',150);
const sep=(await rpc(owner,'generate_invoice_for_period',[c1,'2026-09-01'])).invoice_id;
const oct=(await rpc(owner,'generate_invoice_for_period',[c1,'2026-10-01'])).invoice_id;

await test('only the owner may unlock; the plain API stays frozen',async()=>{
 assert.equal((await line(sep)).q,50);
 assert.equal((await line(oct)).q,50);
 await assert.rejects(save(r1,'2026-09-01',120,50,owner),/hóa đơn phát hành/);
 for(const user of [manager,staff]) {
  await assert.rejects(correct(user,r1,'2026-09-01',120,50,'Ghi nhầm',true),/chủ trọ/);
 }
 for(const user of [other,null]) {
  await assert.rejects(correct(user,r1,'2026-09-01',120,50,'Ghi nhầm',true),/quyền/);
 }
 // The correction flag cannot leak into a later direct write.
 await assert.rejects(save(r1,'2026-09-01',120,50,owner),/hóa đơn phát hành/);
});

await test('preview reports both chained invoices and changes nothing',async()=>{
 const preview=await correct(owner,r1,'2026-09-01',120,50,null,false);
 assert.equal(preview.applied,false);
 assert.equal(Number(preview.old_end),100);
 assert.equal(Number(preview.new_end),120);
 assert.deepEqual(preview.invoices.map(i=>[i.period_month,Number(i.old_quantity),Number(i.new_quantity),i.old_total,i.new_total]),
  [['2026-09-01',50,70,1500,1700],['2026-10-01',50,30,1500,1300]]);
 assert.deepEqual(await reading(r1,'2026-09-01'),{v:100,s:50});
 assert.equal((await line(sep)).q,50);
 assert.equal((await line(oct)).q,50);
 assert.equal((await db.query('select count(*)::int n from meter_corrections')).rows[0].n,0);
 // A preview may be asked before a reason is typed; saving may not.
 await assert.rejects(correct(owner,r1,'2026-09-01',120,50,'  ',true),/lý do/);
 await assert.rejects(correct(owner,r1,'2026-09-01',100,50,'Không đổi',true),/không thay đổi/);
 await assert.rejects(correct(owner,r1,'2026-09-01',40,50,'Sai',true),/lớn hơn hoặc bằng/);
 await assert.rejects(correct(owner,r1,'2026-09-01',160,50,'Vượt tháng sau',true),/thứ tự/);
});

await test('applying updates the reading, both invoices and the log',async()=>{
 const done=await correct(owner,r1,'2026-09-01',120,50,'Ghi nhầm số cuối',true);
 assert.equal(done.applied,true);
 assert.deepEqual(await reading(r1,'2026-09-01'),{v:120,s:50});
 assert.deepEqual(await line(sep),{description:'Tiền điện (50.00 → 120.00)',q:70,a:700});
 assert.deepEqual(await line(oct),{description:'Tiền điện (120.00 → 150.00)',q:30,a:300});
 assert.equal((await invoice(sep)).total,1700);
 assert.equal((await invoice(oct)).total,1300);
 const history=await rpc(staff,'meter_correction_history',[r1,'electricity']);
 assert.equal(history.length,1);
 assert.equal(history[0].reason,'Ghi nhầm số cuối');
 assert.equal(history[0].corrected_by_name,'Chu Tro');
 assert.equal(history[0].invoices.length,2);
 await assert.rejects(rpc(other,'meter_correction_history',[r1,'electricity']),/quyền/);
 await assert.rejects(as(owner,'select * from meter_corrections'),/permission denied/);
 // Invoice changes are audited like any other financial change.
 const audits=(await db.query("select count(*)::int n from audit_logs where table_name='invoices' and record_id=$1 and action='update'",[oct])).rows[0].n;
 assert.ok(audits>=1);
});

await test('a start of its own keeps the next invoice out; paid money is protected',async()=>{
 // Oct: change only the start to a manual value (meter replaced) — Sep invoice untouched.
 const startOnly=await correct(owner,r1,'2026-10-01',150,140,'Thay đồng hồ',true);
 assert.equal(startOnly.manual_start,true);
 assert.deepEqual(startOnly.invoices.map(i=>i.period_month),['2026-10-01']);
 assert.equal((await line(oct)).q,10);
 assert.equal((await line(sep)).q,70);
 // Back to the automatic start: start equal to the previous end clears the manual value.
 await correct(owner,r1,'2026-10-01',150,null,'Bỏ số đầu nhập tay',true);
 assert.deepEqual(await reading(r1,'2026-10-01'),{v:150,s:null});
 assert.equal((await line(oct)).q,30);

 await as(owner,"insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',1300)",[c1,oct]);
 assert.equal((await invoice(oct)).status,'paid');
 // Lowering a paid invoice below what was collected is refused, nothing changes.
 await assert.rejects(correct(owner,r1,'2026-10-01',140,null,'Giảm',true),/đã thu 1\.300 đ, nhiều hơn tổng mới 1\.200/);
 assert.equal((await reading(r1,'2026-10-01')).v,150);
 // Raising it reopens the balance.
 await correct(owner,r1,'2026-10-01',170,null,'Ghi thiếu',true);
 assert.deepEqual(await invoice(oct),{total:1500,paid:1300,status:'partially_paid'});
});

await test('rows without a reading or with a void invoice are handled',async()=>{
 await assert.rejects(correct(owner,r2,'2026-09-01',10,0,'Chưa có',true),/Chưa có chỉ số/);
 await save(r2,'2026-09-01',20,0);
 const inv=(await rpc(owner,'generate_invoice_for_period',[c2,'2026-09-01'])).invoice_id;
 await db.query("update invoices set status='void' where id=$1",[inv]);
 const done=await correct(owner,r2,'2026-09-01',25,0,'Hóa đơn đã hủy',true);
 assert.deepEqual(done.invoices,[]);
 assert.equal((await line(inv)).q,20);
 await assert.rejects(correct(owner,r2,'2026-09-02',25,0,'Sai kỳ',true),/đầu tháng/);
});
