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
assert.ok(manifest.fresh_install.includes('meter_reprice.sql'));
for(const file of manifest.fresh_install) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
// Re-running the migration must be harmless.
await db.exec(await read('meter_reprice.sql'));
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
const setPrices=(from,elec,water)=>rpc(owner,'save_billing_settings',[p1,'per_m3',null,null,from,elec,water]);
const reprice=(user,from,apply)=>rpc(user,'reprice_meter_invoices',[p1,from,apply]);
const lines=async i=>Object.fromEntries((await db.query("select item_type::text t,unit_price::int p,amount::int a from invoice_items where invoice_id=$1 and item_type in ('electricity','water')",[i])).rows.map(r=>[r.t,[r.p,r.a]]));
const invoice=async i=>(await db.query('select total::int,paid_amount::int paid,status::text from invoices where id=$1',[i])).rows[0];

for(const room of [r1,r2]) {
 await save(room,'electricity','2026-09-01',100,0);
 await save(room,'electricity','2026-10-01',150);
 await save(room,'water','2026-09-01',10,0);
 await save(room,'water','2026-10-01',14);
}
const gen=async(c,p)=>(await rpc(owner,'generate_invoice_for_period',[c,p])).invoice_id;
const sep1=await gen(c1,'2026-09-01'),oct1=await gen(c1,'2026-10-01'),oct2=await gen(c2,'2026-10-01');

await test('a corrected price is offered for invoices from its month on',async()=>{
 assert.deepEqual(await lines(oct1),{electricity:[10,500],water:[5,20]});
 // Typo fixed twice in the same month: the newest price wins.
 await setPrices('2026-10-01',30,null);
 await setPrices('2026-10-01',20,null);
 for(const user of [manager,staff,other,null]) {
  await assert.rejects(reprice(user,'2026-10-01',false),/quyền|chủ trọ/);
 }
 const preview=await reprice(owner,'2026-10-01',false);
 assert.equal(preview.applied,false);
 assert.deepEqual(preview.invoices.map(i=>[i.room_code,i.period_month,i.old_total,i.new_total,i.blocked]),
  [['A1','2026-10-01',1520,2020,false],['A2','2026-10-01',1520,2020,false]]);
 assert.deepEqual(preview.invoices[0].lines.map(l=>[l.item_type,Number(l.quantity),l.old_price,l.new_price]),
  [['electricity',50,10,20]]);
 // Preview writes nothing.
 assert.deepEqual(await lines(oct1),{electricity:[10,500],water:[5,20]});
 assert.equal((await invoice(oct1)).total,1520);
});

await test('applying updates totals; paid money blocks lowering a single invoice',async()=>{
 await as(owner,"insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',1520)",[c2,oct2]);
 await rpc(owner,'reprice_meter_invoices',[p1,'2026-10-01',true]);
 assert.deepEqual(await lines(oct1),{electricity:[20,1000],water:[5,20]});
 assert.deepEqual(await invoice(oct1),{total:2020,paid:0,status:(await invoice(oct1)).status});
 assert.deepEqual(await invoice(oct2),{total:2020,paid:1520,status:'partially_paid'});
 // September keeps its own month's price.
 assert.deepEqual(await lines(sep1),{electricity:[10,1000],water:[5,50]});
 // Nothing left to do.
 assert.deepEqual((await reprice(owner,'2026-10-01',false)).invoices,[]);

 // Lowering water below what A2 already paid: A2 is blocked, A1 still updates.
 await as(owner,"insert into payments(contract_id,invoice_id,kind,amount) values($1,$2,'invoice',500)",[c2,oct2]);
 await setPrices('2026-10-01',null,0);
 const preview=await reprice(owner,'2026-10-01',false);
 assert.deepEqual(preview.invoices.map(i=>[i.room_code,i.new_total,i.blocked]),[['A1',2000,false],['A2',2000,true]]);
 await reprice(owner,'2026-10-01',true);
 assert.deepEqual(await lines(oct1),{electricity:[20,1000],water:[0,0]});
 assert.deepEqual(await lines(oct2),{electricity:[20,1000],water:[5,20]});
 assert.equal((await invoice(oct2)).total,2020);
 await assert.rejects(reprice(owner,'2026-10-02',false),/đầu tháng/);
});

await test('void invoices and non-meter water lines are left alone',async()=>{
 await db.query("update invoices set status='void' where id=$1",[sep1]);
 await setPrices('2026-09-01',50,50);
 const preview=await reprice(owner,'2026-09-01',false);
 assert.equal(preview.invoices.some(i=>i.invoice_id===sep1),false);
 // October has its own price rows, so the September price does not reach it;
 // only A2's October, still blocked by what was paid, remains pending.
 assert.deepEqual(preview.invoices.map(i=>[i.room_code,i.period_month,i.blocked]),[['A2','2026-10-01',true]]);
 assert.deepEqual(preview.invoices[0].lines.map(l=>[l.item_type,l.old_price,l.new_price]),[['water',5,0]]);
});
