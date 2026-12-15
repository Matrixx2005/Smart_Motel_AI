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

await test('payment info and QR',async t=>{
 await t.test('only manager/owner can save; any member can read; outsiders cannot',async()=>{
  await assert.rejects(rpc(staff,'management_save_payment_info',[p1,'VCB','123','A','ND']),/Chỉ chủ trọ/);
  await assert.rejects(rpc(other,'management_save_payment_info',[p1,'VCB','123','A','ND']),/Chỉ chủ trọ/);
  await rpc(manager,'management_save_payment_info',[p1,'VCB','0123456789','NGUYEN VAN A','Phong {room}',png,false]);
  await db.exec('drop function public.management_payment_info(uuid); drop function public.management_save_payment_info(uuid,text,text,text,text,text,boolean);');
  const repair = await read('repair_payment_info.sql');
  await db.exec(repair);
  await db.exec(repair);
  assert.equal((await rpc(staff,'management_payment_info',[p1])).account_number,'0123456789');
  await assert.rejects(rpc(other,'management_payment_info',[p1]),/quyền/);
  await assert.rejects(rpc(tenantUser,'management_payment_info',[p1]),/quyền/);
 });
 await t.test('invalid or oversized QR is rejected and keeping/clearing works',async()=>{
  await assert.rejects(rpc(owner,'management_save_payment_info',[p1,'VCB','1','A','n','not-an-image',false]),/QR/);
  await assert.rejects(rpc(owner,'management_save_payment_info',[p1,'VCB','1','A','n','data:image/png;base64,'+'A'.repeat(460000),false]),/QR/);
  await rpc(owner,'management_save_payment_info',[p1,'ACB','999','B','n',null,false]);
  assert.equal((await rpc(owner,'management_payment_info',[p1])).qr_image,png);
  await rpc(owner,'management_save_payment_info',[p1,'ACB','999','B','n',null,true]);
  assert.equal((await rpc(owner,'management_payment_info',[p1])).qr_image,null);
  await rpc(owner,'management_save_payment_info',[p1,'VCB','0123456789','NGUYEN VAN A','ND',png,false]);
 });
 await t.test('direct table access is closed to clients',async()=>{
  await assert.rejects(as(owner,'select * from property_payment_info'),/permission/);
 });
});
await test('tenant portal extras',async t=>{
 await t.test('granted tenant sees payment, active occupants, assets, template; strangers are denied',async()=>{
  const x=await rpc(tenantUser,'tenant_portal_extras',[c1]);
  assert.equal(x.payment.account_number,'0123456789');assert.equal(x.payment.qr_image,png);
  assert.deepEqual(x.occupants.map(o=>o.full_name),['Binh','Lan']);
  assert.equal(x.assets[0].name,'Điều hòa');assert.equal(x.contract_template,'Hợp đồng {{tenant_name}}');
  await assert.rejects(rpc(strangerUser,'tenant_portal_extras',[c1]),/quyền/);
  await assert.rejects(rpc(owner,'tenant_portal_extras',[c1]),/quyền/);
 });
 await t.test('billing hidden property hides payment and compensation',async()=>{
  await db.exec(`update properties set tenant_portal_show_billing=false where id='${p1}'`);
  assert.equal((await rpc(tenantUser,'tenant_portal_extras',[c1])).payment,null);
  await db.exec(`update properties set tenant_portal_show_billing=true where id='${p1}'`);
 });
});
await test('contract renewal requests',async t=>{
 let req;
 await t.test('tenant requests once; duplicates, strangers and bad months are rejected',async()=>{
  await assert.rejects(rpc(strangerUser,'tenant_request_renewal',[c1,6,null]),/quyền/);
  await assert.rejects(rpc(tenantUser,'tenant_request_renewal',[c1,0,null]),/từ 1 đến 60/);
  req=await rpc(tenantUser,'tenant_request_renewal',[c1,6,'Xin gia hạn']);
  await assert.rejects(rpc(tenantUser,'tenant_request_renewal',[c1,3,null]),/đang chờ/);
  assert.equal((await rpc(tenantUser,'tenant_portal_extras',[c1])).renewal.status,'pending');
 });
 await t.test('staff can read but only manager/owner resolve; tenant then sees the answer',async()=>{
  assert.equal((await rpc(staff,'management_renewal_requests',[p1])).length,1);
  await assert.rejects(rpc(other,'management_renewal_requests',[p1]),/quyền/);
  await assert.rejects(rpc(staff,'management_resolve_renewal',[req,true,null]),/Chỉ chủ trọ/);
  await rpc(manager,'management_resolve_renewal',[req,false,'Chưa đồng ý']);
  const r=(await rpc(tenantUser,'tenant_portal_extras',[c1])).renewal;
  assert.equal(r.status,'declined');assert.equal(r.response,'Chưa đồng ý');
  await assert.rejects(rpc(manager,'management_resolve_renewal',[req,true,null]),/đang chờ/);
  assert.equal((await rpc(manager,'management_renewal_requests',[p1])).length,0);
 });
 await t.test('tenant can cancel a pending request and request again; undated contracts need none',async()=>{
  const again=await rpc(tenantUser,'tenant_request_renewal',[c1,12,null]);
  await rpc(tenantUser,'tenant_cancel_renewal',[again]);
  await assert.rejects(rpc(strangerUser,'tenant_cancel_renewal',[again]),/đang chờ/);
  await rpc(tenantUser,'tenant_request_renewal',[c1,2,null]);
  await db.exec(`update contracts set end_date=null where id='${c1}'`);
  await assert.rejects(rpc(tenantUser,'tenant_request_renewal',[c1,2,null]),/không cần gia hạn|đang chờ/);
  await db.exec(`update contracts set end_date='2026-12-31' where id='${c1}'`);
 });
});
await test('request conversation',async t=>{
 const request=id(90);
 await db.exec(`insert into tenant_requests(id,contract_id,description) values('${request}','${c1}','Hỏng vòi nước')`);
 await t.test('tenant, manager and staff read; stranger cannot',async()=>{
  assert.deepEqual(await rpc(tenantUser,'tenant_request_thread',[request]),[]);
  await rpc(staff,'tenant_request_thread',[request]);
  await assert.rejects(rpc(strangerUser,'tenant_request_thread',[request]),/quyền/);
  await assert.rejects(rpc(other,'tenant_request_thread',[request]),/quyền/);
 });
 await t.test('messages carry a server-chosen author; staff and strangers cannot post',async()=>{
  await rpc(tenantUser,'tenant_request_post_message',[request,'Nước chảy mạnh']);
  await rpc(manager,'tenant_request_post_message',[request,'Chiều nay thợ sang']);
  const thread=await rpc(tenantUser,'tenant_request_thread',[request]);
  assert.deepEqual(thread.map(m=>[m.author_kind,m.author_name]),[['tenant','Binh'],['landlord','Chủ trọ / Quản lý']]);
  await assert.rejects(rpc(staff,'tenant_request_post_message',[request,'x']),/quyền/);
  await assert.rejects(rpc(strangerUser,'tenant_request_post_message',[request,'x']),/quyền/);
  await assert.rejects(rpc(tenantUser,'tenant_request_post_message',[request,'   ']),/từ 1 đến 1000/);
  await assert.rejects(rpc(tenantUser,'tenant_request_post_message',[request,'x'.repeat(1001)]),/từ 1 đến 1000/);
 });
 await t.test('tenant cannot reply on a resolved request, landlord still can; revoked tenant is blocked',async()=>{
  await db.exec(`update tenant_requests set status='resolved' where id='${request}'`);
  await assert.rejects(rpc(tenantUser,'tenant_request_post_message',[request,'Cảm ơn']),/đã xử lý/);
  await rpc(owner,'tenant_request_post_message',[request,'Đã xong']);
  await db.exec(`update tenant_requests set status='new' where id='${request}'`);
  await db.exec(`update tenant_login_grants set revoked=true where user_id='${tenantUser}'`);
  await assert.rejects(rpc(tenantUser,'tenant_request_post_message',[request,'Còn không']),/quyền/);
  await assert.rejects(rpc(tenantUser,'tenant_request_thread',[request]),/quyền/);
  await db.exec(`update tenant_login_grants set revoked=false where user_id='${tenantUser}'`);
 });
});

await test('invoice receipts only post money after authorized reconciliation',async()=>{
 const invoice=id(100), first=id(101), second=id(102);
 const image='iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';
 await db.exec(`insert into invoices(id,contract_id,room_id,period_month,subtotal,total,status)
   values('${invoice}','${c1}','${r1}','2026-02-01',1000,1000,'issued')`);
 const submit=(user,receipt,amount,photo=image)=>
   rpc(user,'submit_invoice_receipt',[invoice,receipt,amount,photo]);
 const review=(user,receipt,approve,reason=null)=>
   rpc(user,'review_invoice_receipt',[invoice,receipt,approve,reason]);
 const list=(user,manage,receipt=null)=>rpc(user,'invoice_receipts',[invoice,manage,receipt]);
 const paid=async()=>Number((await db.query('select paid_amount from invoices where id=$1',[invoice])).rows[0].paid_amount);

 await assert.rejects(submit(strangerUser,first,600),/quyền/);
 await assert.rejects(submit(tenantUser,first,1100),/số còn nợ/);
 await assert.rejects(submit(tenantUser,first,600,'YQ=='),/Ảnh/);
 await submit(tenantUser,first,600);
 await submit(tenantUser,first,600);
 await assert.rejects(submit(tenantUser,second,300),/chờ đối soát/);
 assert.equal(await paid(),0);
 assert.equal((await list(tenantUser,false))[0].status,'pending');
 assert.equal((await list(owner,true))[0].image,null);
 assert.equal((await list(owner,true,first))[0].image,image);
 await assert.rejects(list(strangerUser,false,first),/quyền/);
 await assert.rejects(review(staff,first,true),/quyền/);
 await assert.rejects(review(tenantUser,first,true),/quyền/);
 await review(manager,first,true);
 await review(owner,first,true);
 assert.equal(await paid(),600);
 assert.equal((await list(tenantUser,false))[0].status,'approved');
 assert.equal((await db.query('select count(*)::int as n from payments where invoice_id=$1',[invoice])).rows[0].n,1);

 await submit(tenantUser,second,400);
 await rpc(owner,'record_payment_once',[id(103),c1,invoice,'invoice',100,'cash','2026-02-01T00:00:00Z',null]);
 await assert.rejects(review(owner,second,true),/vượt/);
 assert.equal(await paid(),700);
 assert.equal((await list(owner,true)).find(row=>row.id===second).status,'pending');
 await review(owner,second,false,'Số tiền chưa khớp.');
 assert.equal((await list(tenantUser,false,second))[0].reason,'Số tiền chưa khớp.');
 await db.exec(`update properties set tenant_portal_show_billing=false where id='${p1}'`);
 await assert.rejects(list(tenantUser,false,first),/quyền/);
});

await test('tenant monthly meter history and resolved-request feedback',async()=>{
 await db.exec(`update contracts set start_date='2024-01-01' where id='${c1}';
   update properties set tenant_portal_show_billing=true where id='${p1}'`);
 const values=[];
 for(let month=0;month<13;month++){
  const date=new Date(Date.UTC(2024,month,1)).toISOString().slice(0,10);
  for(const type of ['electricity','water'])
   values.push(`('${r1}','${type}','${date}',${100+month*10})`);
 }
 await as(owner,`insert into meter_readings(room_id,meter_type,period_month,reading_value)
   values ${values.join(',')}`);
 const history=await rpc(tenantUser,'tenant_portal_meter_history',[c1]);
 assert.equal(history.length,24);
 for(const type of ['electricity','water']){
  const rows=history.filter(row=>row.meter_type===type);
  assert.equal(rows.length,12);
  assert.equal(rows[0].period_month,'2025-01-01');
  assert.equal(rows[0].consumption,10);
  assert.equal(rows.at(-1).period_month,'2024-02-01');
  assert.equal(rows.at(-1).previous_value,100);
 }
 await assert.rejects(rpc(strangerUser,'tenant_portal_meter_history',[c1]),/quyền/);
 await db.exec(`update properties set tenant_portal_show_billing=false where id='${p1}'`);
 assert.deepEqual(await rpc(tenantUser,'tenant_portal_meter_history',[c1]),[]);
 await db.exec(`update properties set tenant_portal_show_billing=true where id='${p1}'`);

 const resolved=id(120),open=id(121);
 await db.exec(`insert into tenant_requests(id,contract_id,description,status,resolved_at)
   values('${resolved}','${c1}','Đèn hành lang đã sửa','resolved',now()),
         ('${open}','${c1}','Vòi nước cần sửa','in_progress',null)`);
 const submit=(user,request,rating,comment=null)=>
  rpc(user,'tenant_request_submit_feedback',[request,rating,comment]);
 await assert.rejects(submit(strangerUser,resolved,5),/quyền/);
 await assert.rejects(submit(tenantUser,open,5),/sau khi/);
 await assert.rejects(submit(tenantUser,resolved,0),/1 đến 5/);
 await assert.rejects(submit(tenantUser,resolved,5,'x'.repeat(501)),/500 ký tự/);
 await submit(tenantUser,resolved,4,'Đã xử lý nhanh');
 await submit(tenantUser,resolved,4,'Đã xử lý nhanh');
 await assert.rejects(submit(tenantUser,resolved,5,'Khác'),/đã gửi đánh giá/);
 const historyPage=await rpc(tenantUser,'tenant_portal_request_history',
  [c1,'101','0900000001',0,10]);
 const feedback=historyPage.items.find(row=>row.id===resolved).feedback;
 assert.equal(feedback.rating,4);
 assert.equal(feedback.comment,'Đã xử lý nhanh');
 const management=await rpc(manager,'tenant_requests_list',[p1,null,null,'',0,20]);
 assert.equal(management.items.find(row=>row.id===resolved).feedback.rating,4);
 await assert.rejects(as(tenantUser,'select * from tenant_request_feedback'),/permission/);
});
