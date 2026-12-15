import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const id=n=>`00000000-0000-4000-8000-${String(n).padStart(12,'0')}`;
const owner=id(1),other=id(2),manager=id(3),staff=id(4),p1=id(11),p2=id(12),p3=id(13),r1=id(21),r2=id(22);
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
for(const file of manifest.fresh_install.filter(f=>!['management_fixes.sql','property_contract_fix.sql'].includes(f))) {
 await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";',''));
 if(file==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
}
await db.exec(`insert into auth.users(id) values('${owner}'),('${other}'),('${manager}'),('${staff}');
insert into properties(id,name,owner_id) values('${p1}','House 1','${owner}'),('${p2}','House 2','${owner}'),('${p3}','Other house','${other}');
insert into property_members(property_id,user_id,role) values('${p1}','${owner}','owner'),('${p2}','${owner}','owner'),
 ('${p3}','${other}','owner'),('${p1}','${manager}','manager'),('${p1}','${staff}','staff');
insert into rooms(id,property_id,code) values('${r1}','${p1}','101'),('${r2}','${p2}','101');
insert into tenants(id,owner_id,full_name) values('${id(31)}','${owner}','Legacy unassigned'),('${id(32)}','${other}','Other legacy');`);
const migration=await read('management_fixes.sql');
await db.exec(migration);
const contractFix = await read('property_contract_fix.sql');
await db.exec(contractFix);
async function as(user,sql,args=[]) {
 await db.exec('set role authenticated');
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);return await db.query(sql,args);}
 finally {await db.exec('reset role');}
}
async function rpc(user,name,args=[]) {
 return as(user,`select * from ${name}(${args.map((_,i)=>`$${i+1}`).join(',')})`,args);
}
await test('management fixes on the complete Supabase schema',async t=>{
 await t.test('migration reruns and keeps ambiguous legacy profiles accessible for assignment',async()=>{
  await db.exec(migration);
  assert.equal((await rpc(owner,'management_tenants',[p1,0,300,false])).rows.length,0);
  assert.equal((await rpc(owner,'management_tenants',[p1,0,300,true])).rows[0].id,id(31));
  await assert.rejects(rpc(other,'management_tenants',[p1,0,300,false]),/quyền/);
  await rpc(owner,'management_assign_tenant',[p1,id(31)]);
  assert.equal((await rpc(owner,'management_tenants',[p1,0,300,false])).rows.length,1);
  assert.equal((await rpc(owner,'management_tenants',[p2,0,300,false])).rows.length,0);
  await assert.rejects(rpc(owner,'management_assign_tenant',[p2,id(31)]),/đã được gán/);
 });
 let tenant,contract;
 await t.test('create profile and its property membership atomically; manager can see it before a contract',async()=>{
  tenant=(await rpc(owner,'management_create_tenant',[p1,'House 1 tenant','0900000001',null,null,null])).rows[0].id;
  assert.ok((await rpc(manager,'management_tenants',[p1,0,300,false])).rows.some(x=>x.id===tenant));
  assert.equal((await as(manager,'select * from tenants where id=$1',[tenant])).rows.length,1);
  await assert.rejects(rpc(staff,'management_create_tenant',[p1,'Forbidden',null,null,null,null]),/quyền/);
  await assert.rejects(rpc(owner,'management_create_tenant',[p3,'Wrong house',null,null,null,null]),/quyền/);
 });
 await t.test('property tenant listing returns complete stable pages without duplicates',async()=>{
  await db.exec(`insert into tenants(owner_id,full_name) select '${owner}','Bulk '||n from generate_series(1,620) n;
   insert into tenant_property_links select '${p2}',id from tenants where full_name like 'Bulk %';`);
  const seen=[];
  for(let offset=0;;) {const rows=(await rpc(owner,'management_tenants',[p2,offset,300,false])).rows;if(!rows.length)break;seen.push(...rows.map(x=>x.id));offset+=rows.length;}
  assert.equal(seen.length,620);assert.equal(new Set(seen).size,620);
 });
 await t.test('contract creation maintains the property registry',async()=>{
  contract=(await rpc(owner,'create_contract_with_tenant',[r1,tenant,'2026-01-01',null,1000000,0,null])).rows[0].create_contract_with_tenant;
  assert.ok(contract);
  assert.equal((await db.query('select * from tenant_property_links where tenant_id=$1 and property_id=$2',[tenant,p1])).rows.length,1);
 });
 await t.test('second property saves manager-created tenants, rejects mixed properties and retries atomically',async()=>{
  await db.exec(contractFix);
  await db.exec(`insert into property_members(property_id,user_id,role) values('${p2}','${manager}','manager');
   insert into rooms(id,property_id,code) values('${id(23)}','${p2}','102'),('${id(24)}','${p2}','103');`);
  const managerTenant=(await rpc(manager,'management_create_tenant',[p2,'Manager tenant',null,null,null,null])).rows[0].id;
  await assert.rejects(rpc(owner,'create_contract_with_tenant',[r2,tenant,'2026-01-01',null,1000000,0,null]),/không thuộc nhà trọ/);
  await assert.rejects(rpc(owner,'management_create_contract',[id(80),p1,r2,managerTenant,null,null,'2026-01-01',null,1000000,0,null]),/Phòng không thuộc/);
  const saved=await rpc(owner,'create_contract_with_tenant',[r2,managerTenant,'2026-01-01',null,1000000,0,null]);
  assert.ok(saved.rows[0].create_contract_with_tenant);
  await assert.rejects(as(owner,'insert into contract_tenants(contract_id,tenant_id) values($1,$2)',[saved.rows[0].create_contract_with_tenant,tenant]),/không thuộc nhà trọ/);
  const args=[id(81),p2,id(23),null,'Second house new tenant','0900000002','2026-01-01',null,1000000,0,null];
  await assert.rejects(rpc(other,'management_create_contract',args),/quyền/);
  const invalid=[...args];invalid[8]=-1;
  await assert.rejects(rpc(manager,'management_create_contract',invalid),/không hợp lệ/);
  assert.equal((await db.query("select id from tenants where full_name='Second house new tenant'")).rows.length,0);
  await db.exec(`create function force_link_failure() returns trigger language plpgsql as $$begin
    if new.contract_id='${id(81)}' then raise exception 'Forced link failure'; end if; return new; end$$;
    create trigger force_link_failure before insert on contract_tenants for each row execute function force_link_failure();`);
  await assert.rejects(rpc(manager,'management_create_contract',args),/Forced link failure/);
  assert.equal((await db.query("select id from tenants where full_name='Second house new tenant'")).rows.length,0);
  assert.equal((await db.query('select id from contracts where id=$1',[id(81)])).rows.length,0);
  await db.exec('drop trigger force_link_failure on contract_tenants');
  for(let attempt=0;attempt<2;attempt++) assert.equal((await rpc(manager,'management_create_contract',args)).rows[0].management_create_contract,id(81));
  const linked=await db.query('select t.full_name,l.property_id from contract_tenants ct join tenants t on t.id=ct.tenant_id join tenant_property_links l on l.tenant_id=t.id where ct.contract_id=$1',[id(81)]);
  assert.deepEqual(linked.rows,[{full_name:'Second house new tenant',property_id:p2}]);
  assert.equal((await db.query("select id from tenants where full_name='Second house new tenant'")).rows.length,1);
 });
 const png='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';
 await t.test('manager can sign only landlord side, timestamp and actor come from server, repeat is safe',async()=>{
  await assert.rejects(as(owner,'update contracts set tenant_signature=$1 where id=$2',[png,contract]),/ký thay/);
  await assert.rejects(rpc(staff,'management_sign_landlord',[contract,png]),/quyền/);
  await assert.rejects(rpc(other,'management_sign_landlord',[contract,png]),/quyền/);
  await assert.rejects(rpc(owner,'management_sign_landlord',[contract,'not-png']),/PNG/);
  await rpc(owner,'management_sign_landlord',[contract,png]);
  await rpc(owner,'management_sign_landlord',[contract,png]);
  let row=(await db.query('select * from contracts where id=$1',[contract])).rows[0];
  assert.equal(row.landlord_signed_by,owner);assert.ok(row.landlord_signed_at);assert.equal(row.signed_at,null);
  await assert.rejects(rpc(owner,'management_sign_landlord',[contract,png+'DIFFERENT']),/ghi đè/);
  await as(owner,'update contracts set landlord_signed_by=$1,landlord_signed_at=null,signed_at=now() where id=$2',[manager,contract]);
  row=(await db.query('select * from contracts where id=$1',[contract])).rows[0];assert.equal(row.landlord_signed_by,owner);assert.ok(row.landlord_signed_at);assert.equal(row.signed_at,null);
  await assert.rejects(as(owner,'insert into contracts(room_id,start_date,monthly_rent,tenant_signature) values($1,current_date,100,$2)',[r2,png]),/trước khi ký/);
 });
 await t.test('photo registration and cover change validate house, room and storage ownership',async()=>{
  const paths=[`${r1}/a.jpg`,`${r1}/b.jpg`,`${r2}/c.jpg`];
  for(const path of paths) await db.query("insert into storage.objects(bucket_id,name) values('room-photos',$1)",[path]);
  await rpc(owner,'management_register_photo',[r1,paths[0]]);
  await rpc(owner,'management_register_photo',[r1,paths[0]]);
  await rpc(owner,'management_register_photo',[r1,paths[1]]);
  await rpc(owner,'management_register_photo',[r2,paths[2]]);
  const photos=(await db.query('select * from room_photos where room_id=$1 order by sort_order,id',[r1])).rows;
  assert.equal(photos.length,2);assert.notEqual(photos[0].sort_order,photos[1].sort_order);
  await assert.rejects(rpc(staff,'management_set_cover',[r1,photos[1].id]),/quyền/);
  await assert.rejects(rpc(other,'management_set_cover',[r1,photos[1].id]),/quyền/);
  await assert.rejects(rpc(owner,'management_register_photo',[r1,paths[2]]),/ảnh/);
  const foreign=(await db.query('select id from room_photos where room_id=$1',[r2])).rows[0].id;
  await assert.rejects(rpc(owner,'management_set_cover',[r1,foreign]),/không thuộc/);
  await rpc(owner,'management_set_cover',[r1,photos[1].id]);
  assert.equal((await db.query('select id from room_photos where room_id=$1 order by sort_order,id',[r1])).rows[0].id,photos[1].id);
  await rpc(owner,'management_set_cover',[r1,photos[1].id]);
 });
});
await db.close();
