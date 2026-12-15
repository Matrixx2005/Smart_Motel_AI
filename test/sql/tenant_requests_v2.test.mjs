import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { test } from 'node:test';
import assert from 'node:assert/strict';

// Actual PostgreSQL/PLpgSQL engine in memory; synthetic Supabase auth/Storage
// tables. No credentials, remote database or real tenant data is used.
const migration=await readFile(process.argv[2]??new URL('../../database/tenant_requests_v2.sql',import.meta.url),'utf8');
const id=(n)=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const p1=id(1),p2=id(2),r1=id(11),r2=id(12),c1=id(21),c2=id(22),t1=id(31),t2=id(32),u1=id(41),u2=id(42),staff=id(43);
const db=new PGlite();
await db.exec(`
create role anon;create role authenticated;create role service_role bypassrls;
create schema auth;create schema storage;
grant usage on schema public,auth,storage to anon,authenticated,service_role;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create table users(id uuid primary key,full_name text);
create table properties(id uuid primary key,tenant_portal_allow_requests boolean not null default true,deleted_at timestamptz);
create table rooms(id uuid primary key,property_id uuid references properties,code text,deleted_at timestamptz);
create table contracts(id uuid primary key,room_id uuid references rooms,status text);
create table tenants(id uuid primary key,full_name text,phone text,deleted_at timestamptz);
create table contract_tenants(contract_id uuid references contracts,tenant_id uuid references tenants,moved_in_at date,moved_out_at date);
create table property_members(property_id uuid,user_id uuid,role text);
create function get_contract_property(p uuid) returns uuid language sql stable security definer as $$ select r.property_id from contracts c join rooms r on r.id=c.room_id where c.id=p $$;
create function is_property_member(p uuid) returns boolean language sql stable security definer as $$ select exists(select 1 from property_members where property_id=p and user_id=auth.uid()) $$;
create function is_property_manager_or_owner(p uuid) returns boolean language sql stable security definer as $$ select exists(select 1 from property_members where property_id=p and user_id=auth.uid() and role in ('owner','manager')) $$;
create type tenant_request_category as enum ('repair','complaint','amenity_suggestion','other');
create type tenant_request_status as enum ('new','in_progress','resolved');
create table tenant_requests(id uuid primary key default gen_random_uuid(),contract_id uuid references contracts,
 category tenant_request_category default 'other',description text,status tenant_request_status not null default 'new',
 landlord_note text,photo_path text,created_at timestamptz not null default now(),updated_at timestamptz not null default now());
alter table tenant_requests enable row level security;
create policy old_select on tenant_requests for select to authenticated using (is_property_member(get_contract_property(contract_id)));
create policy old_update on tenant_requests for update to authenticated using (is_property_manager_or_owner(get_contract_property(contract_id)));
grant select,update,delete on tenant_requests to authenticated;
create function tenant_portal_submit_request(text,text,text,text,text default null) returns jsonb language sql as $$ select '{}'::jsonb $$;
create table storage.buckets(id text primary key,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb,unique(bucket_id,name));
alter table storage.objects enable row level security;
grant select,insert on storage.objects to anon,authenticated;
insert into storage.buckets(id,public) values('tenant-request-photos',false);
insert into users values('${u1}','Chủ A'),('${u2}','Chủ B'),('${staff}','Nhân viên');
insert into properties(id) values('${p1}'),('${p2}');
insert into rooms(id,property_id,code) values('${r1}','${p1}','P1'),('${r2}','${p2}','P1');
insert into contracts values('${c1}','${r1}','active'),('${c2}','${r2}','active');
insert into tenants(id,full_name,phone) values('${t1}','Người A','0900000001'),('${t2}','Người B','0900000002');
insert into contract_tenants(contract_id,tenant_id) values('${c1}','${t1}'),('${c2}','${t2}');
insert into property_members values('${p1}','${u1}','owner'),('${p2}','${u2}','owner'),('${p1}','${staff}','staff');
insert into tenant_requests(id,contract_id,description,photo_path) values('${id(99)}','${c1}','Legacy evidence','legacy.jpg');
`);
await db.exec(migration);

async function as(role,user,sql,args=[]){
  await db.exec(`set role ${role}`);
  try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user??'']);return await db.query(sql,args);}
  finally {await db.exec('reset role');}
}
async function rpc(role,user,name,values){
  const result=await as(role,user,`select ${name}(${values.map((_,i)=>`$${i+1}`).join(',')}) as value`,values);
  return result.rows[0].value;
}
async function begin(exts=['jpg'],attempt=randomUUID(),contract=c1,phone='0900000001'){
  return {attempt,...await rpc('anon',null,'tenant_portal_begin_request',[contract,'P1',phone,attempt,exts])};
}
async function upload(paths,metadata={size:100,mimetype:'image/jpeg'}){
  for(const path of paths)await as('anon',null,"insert into storage.objects(bucket_id,name,metadata) values('tenant-request-photos',$1,$2)",[path,metadata]);
}
async function submit(batch,{contract=c1,phone='0900000001',description='Vòi nước rò rỉ',category='repair'}={}){
  return rpc('anon',null,'tenant_portal_submit_request_v2',[contract,'P1',phone,batch.attempt,batch.batch_id,category,description]);
}
async function ready(){const b=await begin();await upload(b.photo_paths);const s=await submit(b);return s.request_id;}
async function version(request){return (await db.query('select updated_at::text as v from tenant_requests where id=$1',[request])).rows[0].v;}
async function update(request,v,status=null,edit=false,reply=null,user=u1){return rpc('authenticated',user,'tenant_request_update',[request,v,status,edit,reply]);}
async function reset(){
  await db.exec(`truncate tenant_requests cascade;truncate storage.objects;truncate tenant_request_upload_batches;
    update contracts set status='active';update contract_tenants set moved_out_at=null;
    update tenants set deleted_at=null;update properties set tenant_portal_allow_requests=true;`);
}

await test('tenant requests PostgreSQL integration',async(t)=>{
  await t.test('migration is repeatable and backfills legacy photos without duplication',async()=>{
    await db.exec(migration);const rows=await db.query('select * from tenant_request_photos where request_id=$1',[id(99)]);
    assert.equal(rows.rows.length,1);assert.equal(rows.rows[0].storage_path,'legacy.jpg');
  });
  async function scenario(name,fn){await t.test(name,async()=>{await reset();await fn();});}
  await scenario('raw public uploads and direct reservation reads are denied',async()=>{
    await assert.rejects(upload(['random.jpg']),/row-level security/);
    await assert.rejects(as('anon',null,'select * from tenant_request_upload_batches'),/permission denied/);
    await assert.rejects(rpc('anon',null,'tenant_portal_submit_request',['P1','0900000001','repair','Test',null]),/permission denied/);
  });
  await scenario('current occupant obtains at most five unguessable, retryable paths',async()=>{
    const b=await begin(['jpg','png','webp','jpg','jpg']);assert.equal(new Set(b.photo_paths).size,5);
    const again=await begin(['jpg','png','webp','jpg','jpg'],b.attempt);assert.deepEqual(again.photo_paths,b.photo_paths);
    await assert.rejects(begin(Array(6).fill('jpg')),/tối đa 5/);
    await assert.rejects(begin(['exe']),/JPG/);
    await upload(b.photo_paths);const anonymous=await as('anon',null,'select * from storage.objects');assert.equal(anonymous.rows.length,0);
  });
  await scenario('wrong phone, ended contract and moved-out tenant cannot reserve',async()=>{
    await assert.rejects(begin(['jpg'],randomUUID(),c1,'0900000002'),/Không thể/);
    await db.exec(`update contracts set status='ended' where id='${c1}'`);await assert.rejects(begin(),/Không thể/);
    await db.exec(`update contracts set status='active';update contract_tenants set moved_out_at=current_date where contract_id='${c1}'`);await assert.rejects(begin(),/Không thể/);
  });
  await scenario('missing evidence prevents submission; retry completes once with same request id',async()=>{
    const b=await begin();await assert.rejects(submit(b),/Ảnh chưa/);
    await upload(b.photo_paths);const s=await submit(b);const retry=await submit(b);
    assert.equal(s.request_id,retry.request_id);
    const again=await begin(['jpg'],b.attempt);assert.equal(again.already_submitted,true);
    assert.equal((await db.query('select count(*)::int as n from tenant_requests')).rows[0].n,1);
  });
  await scenario('all five attachments retain gallery order and legacy compatibility',async()=>{
    const b=await begin(Array(5).fill('jpg'));await upload(b.photo_paths);const s=await submit(b);
    const result=await rpc('authenticated',u1,'tenant_requests_list',[p1,null,null,'',0,20]);
    assert.deepEqual(result.items[0].photo_paths,b.photo_paths);assert.equal(result.items[0].photo_path,b.photo_paths[0]);
    assert.equal(result.items[0].sender_name,'Người A');assert.equal(result.items[0].events.length,1);assert.equal(result.items[0].id,s.request_id);
  });
  await scenario('expired, mismatched and invalid metadata batches cannot finalize',async()=>{
    const b=await begin();await upload(b.photo_paths,{size:6000000,mimetype:'image/jpeg'});await assert.rejects(submit(b),/Ảnh chưa/);
    await assert.rejects(submit(b,{contract:c2,phone:'0900000002'}),/hết hạn/);
    await db.query("update tenant_request_upload_batches set expires_at=now()-interval '1 minute' where id=$1",[b.batch_id]);
    await assert.rejects(submit(b),/hết hạn/);
  });
  await scenario('rate limit caps new reservations; legitimate retries do not use another slot',async()=>{
    for(let i=0;i<10;i++)await begin([]);await assert.rejects(begin([]),/quá nhiều/);
    const row=(await db.query('select client_request_id from tenant_request_upload_batches limit 1')).rows[0];
    await begin([],row.client_request_id);
  });
  await scenario('status and reply updates preserve each other and reject stale versions',async()=>{
    const request=await ready();let v=await version(request);await update(request,v,null,true,'Đã hẹn thợ');
    await assert.rejects(update(request,v,'resolved'),/vừa được/);
    v=await version(request);await update(request,v,'in_progress');
    const row=(await db.query('select status,landlord_note from tenant_requests where id=$1',[request])).rows[0];
    assert.equal(row.status,'in_progress');assert.equal(row.landlord_note,'Đã hẹn thợ');
    v=await version(request);await update(request,v,null,true,'Phản hồi mới');
    assert.equal((await db.query('select status from tenant_requests where id=$1',[request])).rows[0].status,'in_progress');
  });
  await scenario('resolution and reopen track timestamps and actor history',async()=>{
    const request=await ready();await update(request,await version(request),'resolved');
    assert.ok((await db.query('select resolved_at from tenant_requests where id=$1',[request])).rows[0].resolved_at);
    await update(request,await version(request),'in_progress');
    assert.equal((await db.query('select resolved_at from tenant_requests where id=$1',[request])).rows[0].resolved_at,null);
    const list=await rpc('authenticated',u1,'tenant_requests_list',[p1,null,null,'',0,20]);assert.equal(list.items[0].events[0].actor_name,'Chủ A');
  });
  await scenario('staff can read but cannot manage; other properties cannot read or sign',async()=>{
    const request=await ready();const v=await version(request);
    assert.equal((await rpc('authenticated',staff,'tenant_request_counts',[p1])).new,1);
    await assert.rejects(update(request,v,'resolved',false,null,staff),/không có quyền/);
    await assert.rejects(rpc('authenticated',u2,'tenant_requests_list',[p1,null,null,'',0,20]),/không có quyền/);
    await assert.rejects(as('authenticated',u1,"update tenant_requests set status='resolved' where id=$1",[request]),/permission denied/);
    assert.equal((await as('authenticated',u2,'select * from storage.objects')).rows.length,0);
    assert.equal((await as('authenticated',u1,'select * from storage.objects')).rows.length,1);
  });
  await scenario('history stays visible when new submissions are disabled',async()=>{
    await ready();await db.query('update properties set tenant_portal_allow_requests=false where id=$1',[p1]);
    const result=await rpc('anon',null,'tenant_portal_request_history',[c1,'P1','0900000001',0,10]);
    assert.equal(result.can_submit,false);assert.equal(result.total,1);await assert.rejects(begin(),/Không thể/);
  });
  await scenario('service-only signing helper returns verified contract photos exclusively',async()=>{
    const b=await begin();await upload(b.photo_paths);await submit(b);
    const other=await begin(['jpg'],randomUUID(),c2,'0900000002');await upload(other.photo_paths);await submit(other,{contract:c2,phone:'0900000002'});
    const paths=await rpc('service_role',null,'tenant_request_verified_photo_paths',[c1,'P1','0900000001',[...b.photo_paths,...other.photo_paths]]);
    assert.deepEqual(paths,b.photo_paths);
    await assert.rejects(rpc('anon',null,'tenant_request_verified_photo_paths',[c1,'P1','0900000001',b.photo_paths]),/permission denied/);
  });
  await scenario('search/category/status filters and pagination reflect only selected property',async()=>{
    await submit(await begin([]));const second=await begin([]);await submit(second,{category:'complaint',description:'Tiếng ồn sau 23 giờ'});
    const result=await rpc('authenticated',u1,'tenant_requests_list',[p1,'new','complaint','23 giờ',0,20]);
    assert.equal(result.total,1);assert.equal(result.items[0].category,'complaint');
    assert.equal((await rpc('authenticated',u2,'tenant_requests_list',[p2,null,null,'',0,20])).total,0);
  });
});
await db.close();
