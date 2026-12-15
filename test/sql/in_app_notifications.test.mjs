import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),manager=id(3),staff=id(4),tenantUser=id(5),strangerUser=id(6);
const p1=id(11),r1=id(21),c1=id(31),t1=id(41),t2=id(42),t3=id(43);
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
insert into rooms(id,property_id,code) values('${r1}','${p1}','101');
insert into tenants(id,owner_id,full_name,phone) values('${t1}','${owner}','Binh','0900000001'),('${t2}','${owner}','Lan','0900000002'),('${t3}','${owner}','Left','0900000003');
insert into contracts(id,room_id,start_date,end_date,monthly_rent,deposit_amount,status) values('${c1}','${r1}','2026-01-01','2026-12-31',1000,0,'active');
insert into contract_tenants(contract_id,tenant_id,is_representative,moved_in_at,moved_out_at) values
 ('${c1}','${t1}',true,'2026-01-01',null),('${c1}','${t2}',false,'2026-01-01',null),('${c1}','${t3}',false,'2026-01-01','2026-06-01');
insert into room_assets(room_id,name,quantity,condition) values('${r1}','Điều hòa',1,'good');
insert into contract_templates(property_id,content) values('${p1}','Hợp đồng {{tenant_name}}');`);
async function as(user,sql,args=[],role='authenticated'){
 await db.exec(`set role ${role}`);
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
const rpc=async(user,name,args=[])=>(await as(user,`select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) as v`,args)).rows[0].v;
await as(null,'select public.tenant_account_bind($1,$2,$3,$4,$5)',[owner,c1,t1,tenantUser,'84900000001'],'service_role');
const png='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';

await test('notification scopes, read state, financial updates and revoked access',async()=>{
 const invoice=id(100),receipt=id(101),request=id(102);
 const feed=user=>rpc(user,'app_notifications',[null,c1]);
 const house=user=>rpc(user,'app_notifications',[p1,null]);
 await assert.rejects(house(other),/quyền/);
 await assert.rejects(feed(strangerUser),/quyền/);
 await assert.rejects(rpc(owner,'app_notifications',[p1,c1]),/quyền/);
 await assert.rejects(as(null,'select app_notifications($1,$2)',[p1,null],'anon'),/permission/);
 await db.exec(`update contracts set end_date=current_date+10 where id='${c1}';
   insert into invoices(id,contract_id,room_id,period_month,due_date,subtotal,total,status)
   values('${invoice}','${c1}','${r1}',date_trunc('month',current_date),current_date-1,1000,1000,'issued');
   insert into tenant_requests(id,contract_id,description) values('${request}','${c1}','Vòi nước bị rò');`);
 let tenantFeed=await feed(tenantUser),ownerFeed=await house(owner);
 assert(tenantFeed.items.some(n=>n.kind==='invoice'&&n.target_id===invoice));
 assert(ownerFeed.items.some(n=>n.kind==='request'&&n.target_id===request));
 assert(ownerFeed.items.some(n=>n.kind==='contract'&&n.target_id===c1));
 const expiry=ownerFeed.items.find(n=>n.kind==='contract');
 await rpc(owner,'app_notifications_mark_read',[p1,null,expiry.id]);
 assert((await house(owner)).items.find(n=>n.id===expiry.id).is_read);
 assert(!(await house(manager)).items.find(n=>n.id===expiry.id).is_read);
 await assert.rejects(rpc(owner,'app_notifications_mark_read',[p1,null,'forged']),/khả dụng/);
 await rpc(tenantUser,'submit_invoice_receipt',[invoice,receipt,600,'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB']);
 assert((await house(owner)).items.some(n=>n.kind==='receipt'));
 assert(!(await house(staff)).items.some(n=>n.kind==='receipt'));
 const pending=(await feed(tenantUser)).items.find(n=>n.kind==='receipt');
 await rpc(tenantUser,'app_notifications_mark_read',[null,c1,pending.id]);
 await rpc(owner,'review_invoice_receipt',[invoice,receipt,false,'Thông tin chưa khớp']);
 const rejected=(await feed(tenantUser)).items.find(n=>n.kind==='receipt');
 assert(rejected.title.includes('từ chối'));
 assert(rejected.body.includes('Thông tin chưa khớp'));
 assert.equal(rejected.is_read,false);
 await rpc(tenantUser,'submit_invoice_receipt',[invoice,id(105),600,'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB']);
 await rpc(owner,'review_invoice_receipt',[invoice,id(105),true,null]);
 assert((await feed(tenantUser)).items.some(n=>n.title==='Biên lai đã được xác nhận'));
 await rpc(owner,'tenant_request_post_message_once',[request,'Thợ sẽ đến chiều nay',id(103)]);
 assert((await feed(tenantUser)).items.some(n=>n.id.startsWith('reply:')));
 await rpc(tenantUser,'tenant_chat_send',[c1,id(104),'Chào chủ trọ']);
 assert((await house(owner)).items.some(n=>n.kind==='chat'));
 assert(!(await house(staff)).items.some(n=>n.kind==='chat'));
 await rpc(owner,'app_notifications_mark_read',[p1,null,null]);
 assert.equal((await house(owner)).unread_count,0);
 await db.exec(await read('in_app_notifications.sql'));
 assert.equal((await house(owner)).unread_count,0);
 await db.exec(`update properties set tenant_portal_show_billing=false where id='${p1}'`);
 assert(!(await feed(tenantUser)).items.some(n=>['invoice','receipt'].includes(n.kind)));
 await rpc(owner,'tenant_account_revoke',[c1,t1]);
 await assert.rejects(feed(tenantUser),/quyền/);
 await assert.rejects(rpc(tenantUser,'app_notifications_mark_read',[null,c1,null]),/quyền/);
 await assert.rejects(as(owner,'select * from app_notification_reads'),/permission/);
});
await db.close();

