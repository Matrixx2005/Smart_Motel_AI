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
assert.ok(manifest.fresh_install.includes('meter_tools.sql'));
for(const file of manifest.fresh_install) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
// Re-running the migration must be harmless.
await db.exec(await read('meter_tools.sql'));
await db.exec(`insert into auth.users(id) values('${owner}'),('${other}'),('${manager}'),('${staff}');
insert into properties(id,name,owner_id,water_billing_method) values('${p1}','House','${owner}','per_m3');
insert into property_members(property_id,user_id,role) values('${p1}','${owner}','owner'),('${p1}','${manager}','manager'),('${p1}','${staff}','staff');
insert into rooms(id,property_id,code,floor) values('${r1}','${p1}','A1',1),('${r2}','${p1}','A2',1);
insert into tenants(id,owner_id,full_name) values('${t1}','${owner}','Binh'),('${t2}','${owner}','Lan');
insert into contracts(id,room_id,start_date,monthly_rent,deposit_amount,status) values
 ('${c1}','${r1}','2026-01-01',1000,0,'active'),('${c2}','${r2}','2026-01-01',1000,0,'active');
insert into contract_tenants(contract_id,tenant_id,is_representative,moved_in_at) values('${c1}','${t1}',true,'2026-01-01'),('${c2}','${t2}',true,'2026-01-01');
insert into property_rates(property_id,meter_type,unit_price,effective_from) values
 ('${p1}','electricity',10,'2026-01-01'),('${p1}','water',5,'2026-01-01');`);
async function as(user,sql,args=[]){
 await db.exec('set role authenticated');
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
const rpc=async(user,name,args=[])=>(await as(user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as v`,args)).rows[0].v;
const save=(room,type,period,value,start=null)=>as(staff,
 `insert into meter_readings(room_id,meter_type,period_month,reading_value,start_value) values($1,$2,$3,$4,$5)`,[room,type,period,value,start]);
const fill=(user,apply)=>rpc(user,'fill_missing_meter_lines',[p1,apply]);
const lines=async i=>Object.fromEntries((await db.query("select item_type::text t,quantity::float q,unit_price::int p,amount::int a,description d from invoice_items where invoice_id=$1 and item_type in ('electricity','water')",[i])).rows.map(r=>[r.t,[r.q,r.p,r.a,r.d]]));
const invoice=async i=>(await db.query('select total::int,paid_amount::int paid,status::text from invoices where id=$1',[i])).rows[0];

for(const room of [r1,r2]) {
 await save(room,'electricity','2026-09-01',100,0);
 await save(room,'water','2026-09-01',10,0);
}
const gen=async(c,p)=>(await rpc(owner,'generate_invoice_for_period',[c,p])).invoice_id;
const sep1=await gen(c1,'2026-09-01'),sep2=await gen(c2,'2026-09-01');

await test('invoices with readings but no meter lines are found and filled',async()=>{
 // Simulate invoices made before the readings existed.
 await db.query("delete from invoice_items where item_type in ('electricity','water')");
 assert.equal((await invoice(sep1)).total,1000);
 await as(owner,"insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',1000)",[c2,sep2]);
 assert.equal((await invoice(sep2)).status,'paid');
 for(const user of [staff,other,null]) await assert.rejects(fill(user,false),/quyền/);
 await assert.rejects(fill(manager,true),/chủ trọ/);
 const preview=await fill(manager,false);
 assert.deepEqual(preview.invoices.map(i=>[i.room_code,i.old_total,i.new_total,i.problem]),
  [['A1',1000,2050,null],['A2',1000,2050,null]]);
 assert.deepEqual(preview.invoices[0].lines.map(l=>[l.item_type,Number(l.start),Number(l.end),Number(l.quantity),l.unit_price,l.amount]),
  [['electricity',0,100,100,10,1000],['water',0,10,10,5,50]]);
 assert.deepEqual(await lines(sep1),{});
 const done=await fill(owner,true);
 assert.equal(done.applied,true);
 assert.deepEqual(await lines(sep1),{electricity:[100,10,1000,'Tiền điện (0 → 100)'],water:[10,5,50,'Tiền nước (0 → 10)']});
 assert.equal((await invoice(sep1)).total,2050);
 // A paid invoice that gains a line now has money left to collect.
 assert.deepEqual(await invoice(sep2),{total:2050,paid:1000,status:(await invoice(sep2)).status});
 assert.notEqual((await invoice(sep2)).status,'paid');
 assert.deepEqual((await fill(owner,false)).invoices,[]);
});

await test('a missing start or price is reported, not guessed',async()=>{
 await save(r1,'electricity','2026-10-01',150);
 await save(r1,'water','2026-10-01',14);
 const oct=await gen(c1,'2026-10-01');
 await db.query("delete from invoice_items where invoice_id=$1 and item_type in ('electricity','water')",[oct]);
 // Without a first reading there is no start for November.
 await db.query("delete from property_rates where meter_type='water'");
 const preview=await fill(owner,false);
 assert.deepEqual(preview.invoices.map(i=>[i.room_code,i.period_month,i.lines.map(l=>l.item_type),i.problem]),
  [['A1','2026-10-01',['electricity'],'chưa cài đơn giá nước cho kỳ 10/2026']]);
 await fill(owner,true);
 assert.deepEqual(Object.keys(await lines(oct)),['electricity']);
});

await test('a meter that runs backwards is reported, never billed negative',async()=>{
 // Old data saved before the order check existed: 150 in October, 34 in November.
 await db.exec('alter table meter_readings disable trigger trg_meter_guard_release');
 await db.query("insert into meter_readings(room_id,meter_type,period_month,reading_value) values($1,'electricity','2026-11-01',34)",[r1]);
 await db.exec('alter table meter_readings enable trigger trg_meter_guard_release');
 await db.query("insert into property_rates(property_id,meter_type,unit_price,effective_from) values($1,'water',5,'2026-01-01')",[p1]);
 const nov=(await db.query("insert into invoices(contract_id,room_id,period_month,issue_date,due_date,status) values($1,$2,'2026-11-01','2026-11-30','2026-12-10','draft') returning id",[c1,r1])).rows[0].id;
 const preview=await fill(owner,false);
 const row=preview.invoices.find(i=>i.invoice_id===nov);
 assert.deepEqual(row.lines,[]);
 assert.equal(row.new_total,row.old_total);
 assert.equal(row.problem,'điện số cuối 34 nhỏ hơn số đầu 150 (kiểm tra lại chỉ số)');
 await fill(owner,true);
 assert.deepEqual(await lines(nov),{});
});

await test('meter photos attach to a saved reading only',async()=>{
 const path=`${r1}/2026-09-electricity-1.jpg`;
 await assert.rejects(rpc(staff,'set_meter_photo',[r2,'electricity','2026-12-01',null]),/Lưu chỉ số trước/);
 await assert.rejects(rpc(staff,'set_meter_photo',[r1,'electricity','2026-09-01',path]),/Không tìm thấy ảnh/);
 await db.query("insert into storage.objects(bucket_id,name) values('meter-photos',$1),('room-photos',$2)",[path,`${r1}/x.jpg`]);
 await assert.rejects(rpc(staff,'set_meter_photo',[r1,'electricity','2026-09-01',`${r1}/x.jpg`]),/Không tìm thấy ảnh/);
 await assert.rejects(rpc(staff,'set_meter_photo',[r2,'electricity','2026-09-01',path]),/Không tìm thấy ảnh/);
 await assert.rejects(rpc(other,'set_meter_photo',[r1,'electricity','2026-09-01',path]),/quyền/);
 // Works even though September is already invoiced: the reading is unchanged.
 assert.equal(await rpc(staff,'set_meter_photo',[r1,'electricity','2026-09-01',path]),null);
 const row=async()=>(await db.query("select photo_url,reading_value::int v from meter_readings where room_id=$1 and meter_type='electricity' and period_month='2026-09-01'",[r1])).rows[0];
 assert.deepEqual(await row(),{photo_url:path,v:100});
 assert.equal(await rpc(staff,'set_meter_photo',[r1,'electricity','2026-09-01',null]),path);
 assert.equal((await row()).photo_url,null);
 // Storage policies: members read and upload, only managers delete.
 await db.exec('grant select,insert,delete on storage.objects to authenticated');
 const can=async(user,sql)=>{try{await as(user,sql);return true;}catch{return false;}};
 const ins=n=>`insert into storage.objects(bucket_id,name) values('meter-photos','${r1}/${n}.jpg')`;
 assert.equal(await can(staff,ins('a')),true);
 assert.equal(await can(other,ins('b')),false);
 assert.equal((await as(other,"select count(*)::int n from storage.objects where bucket_id='meter-photos'")).rows[0].n,0);
 assert.equal((await as(staff,"select count(*)::int n from storage.objects where bucket_id='meter-photos'")).rows[0].n,2);
});
