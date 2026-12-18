import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),manager=id(3),staff=id(4),tenantUser=id(5),strangerUser=id(6);
const p1=id(11),r1=id(21),r2=id(22),c1=id(31),c2=id(32),t1=id(41),t2=id(42);
const inv=id(100),paid=id(101),draft=id(102),otherInv=id(103);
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
await db.exec(`insert into auth.users(id,phone,raw_app_meta_data) values('${owner}',null,'{}'),('${other}',null,'{}'),('${manager}',null,'{}'),('${staff}',null,'{}'),
 ('${tenantUser}','84900000001','{"tenant_account":true}'),('${strangerUser}','84900000009','{"tenant_account":true}');
insert into properties(id,name,owner_id) values('${p1}','House 1','${owner}');
insert into property_members(property_id,user_id,role) values('${p1}','${owner}','owner'),('${p1}','${manager}','manager'),('${p1}','${staff}','staff');
insert into rooms(id,property_id,code) values('${r1}','${p1}','101'),('${r2}','${p1}','102');
insert into tenants(id,owner_id,full_name,phone) values('${t1}','${owner}','Binh','0900000001'),('${t2}','${owner}','Lan','0900000002');
insert into contracts(id,room_id,start_date,monthly_rent,deposit_amount,status) values
 ('${c1}','${r1}','2026-01-01',1000,0,'active'),('${c2}','${r2}','2026-01-01',1000,0,'active');
insert into contract_tenants(contract_id,tenant_id,is_representative,moved_in_at) values
 ('${c1}','${t1}',true,'2026-01-01'),('${c2}','${t2}',true,'2026-01-01');
insert into invoices(id,contract_id,room_id,period_month,due_date,subtotal,total,paid_amount,status) values
 ('${inv}','${c1}','${r1}','2026-11-01',current_date-1,1000,1000,200,'partially_paid'),
 ('${paid}','${c1}','${r1}','2026-10-01',null,1000,1000,1000,'paid'),
 ('${draft}','${c1}','${r1}','2026-12-01',null,1000,1000,0,'draft'),
 ('${otherInv}','${c2}','${r2}','2026-11-01',null,1000,1000,0,'issued');`);
async function as(user,sql,args=[],role='authenticated'){
 await db.exec(`set role ${role}`);
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
const rpc=async(user,name,args=[])=>(await as(user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as v`,args)).rows[0].v;
await as(null,'select public.tenant_account_bind($1,$2,$3,$4,$5)',[owner,c1,t1,tenantUser,'84900000001'],'service_role');

await test('only managers remind outstanding invoices, tenants see only their own',async()=>{
 await assert.rejects(rpc(staff,'send_payment_reminder',[inv,null]),/quyền/);
 await assert.rejects(rpc(other,'send_payment_reminder',[inv,null]),/quyền/);
 await assert.rejects(rpc(tenantUser,'send_payment_reminder',[inv,null]),/quyền/);
 await assert.rejects(as(null,'select send_payment_reminder($1,$2)',[inv,null],'anon'),/permission/);
 await assert.rejects(rpc(owner,'send_payment_reminder',[paid,null]),/không còn khoản/);
 await assert.rejects(rpc(owner,'send_payment_reminder',[draft,null]),/không còn khoản/);
 await assert.rejects(rpc(owner,'send_payment_reminder',[inv,'x'.repeat(501)]),/500/);
 const sent=await rpc(manager,'send_payment_reminder',[inv,'  Nhớ nộp trước thứ Sáu  ']);
 assert.ok(sent.id);
 await assert.rejects(rpc(owner,'send_payment_reminder',[inv,null]),/ít phút/);
 await rpc(owner,'send_payment_reminder',[otherInv,null]);
 await assert.rejects(as(tenantUser,'select * from payment_reminders'),/permission/);

 let mine=await rpc(tenantUser,'tenant_payment_reminders',[c1]);
 assert.equal(mine.length,1);
 assert.equal(mine[0].invoice_id,inv);
 assert.equal(mine[0].message,'Nhớ nộp trước thứ Sáu');
 assert.equal(Number(mine[0].remaining),800);
 assert.equal(mine[0].seen_at,null);
 await assert.rejects(rpc(tenantUser,'tenant_payment_reminders',[c2]),/quyền/);
 await assert.rejects(rpc(strangerUser,'tenant_payment_reminders',[c1]),/quyền/);

 let status=await rpc(staff,'payment_reminder_status',[p1]);
 assert.equal(status.find(s=>s.invoice_id===inv).seen_at,null);
 await assert.rejects(rpc(other,'payment_reminder_status',[p1]),/quyền/);
 // A tenant cannot mark reminders belonging to another contract.
 const foreign=(await db.query('select id from payment_reminders where contract_id=$1',[c2])).rows[0].id;
 await rpc(tenantUser,'tenant_payment_reminders_seen',[c1,[mine[0].id,foreign]]);
 assert.equal((await db.query('select seen_at from payment_reminders where id=$1',[foreign])).rows[0].seen_at,null);
 status=await rpc(owner,'payment_reminder_status',[p1]);
 assert.ok(status.find(s=>s.invoice_id===inv).seen_at);

 await db.exec(`update invoices set paid_amount=total,status='paid' where id='${inv}'`);
 mine=await rpc(tenantUser,'tenant_payment_reminders',[c1]);
 assert.equal(mine.length,0);
 status=await rpc(owner,'payment_reminder_status',[p1]);
 assert.equal(status.some(s=>s.invoice_id===inv),false);
});

await test('hidden billing blocks reminders',async()=>{
 await db.exec(`update properties set tenant_portal_show_billing=false where id='${p1}';
   update invoices set paid_amount=0,status='issued' where id='${inv}';
   update payment_reminders set created_at=created_at-interval '1 hour';`);
 await assert.rejects(rpc(owner,'send_payment_reminder',[inv,null]),/ẩn hóa đơn/);
 assert.equal((await rpc(tenantUser,'tenant_payment_reminders',[c1])).length,0);
});
