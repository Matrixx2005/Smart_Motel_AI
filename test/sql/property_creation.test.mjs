import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';
const db=new PGlite();
const sql=name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
const owner='00000000-0000-4000-8000-000000000001',tenant='00000000-0000-4000-8000-000000000002';
await db.exec(`create role anon;create role authenticated;create schema auth;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create table auth.users(id uuid primary key,phone text,raw_user_meta_data jsonb default '{}',raw_app_meta_data jsonb default '{}');
grant usage on schema auth,public to anon,authenticated;
insert into auth.users values('${owner}','0900000001','{"full_name":"Owner"}','{}'),('${tenant}','0900000002','{}','{"tenant_account":true}');`);
await db.exec((await sql('supabase_migration.sql')).replace('create extension if not exists "pgcrypto";',''));
await db.exec(await sql('rls_policies_part2.sql'));
const patch=await sql('property_creation_fix.sql');await db.exec(patch);
async function as(user,query,args=[]) {
 await db.exec('set role authenticated');
 try {await db.query("select set_config('request.jwt.claim.sub',$1,false)",[user]);return await db.query(query,args);}
 finally {await db.exec('reset role');}
}
await test('focused property creation repair works with the base schema alone',async t=>{
 await t.test('repeatable fix creates missing legacy profile, property and owner membership together',async()=>{
  await db.exec(patch);
  assert.equal((await db.query('select count(*)::int n from users')).rows[0].n,0);
  const p=(await as(owner,"select * from create_property_with_owner(' House ',null,1,10)")).rows[0];
  assert.equal(p.name,'House');assert.equal(p.owner_id,owner);
  assert.equal((await db.query('select full_name from users where id=$1',[owner])).rows[0].full_name,'Owner');
  assert.equal((await db.query('select role from property_members where property_id=$1',[p.id])).rows[0].role,'owner');
  assert.equal((await db.query('select count(*)::int n from properties')).rows[0].n,1);
 });
 await t.test('invalid inputs and tenant identities cannot create properties',async()=>{
  const before=(await db.query('select count(*)::int n from properties')).rows[0].n;
  for(const args of [['',null,1,10],['House',null,null,10],['House',null,0,10]]) {
   await assert.rejects(as(owner,'select create_property_with_owner($1,$2,$3,$4)',args),/không hợp lệ/);
  }
  await assert.rejects(as(tenant,"select create_property_with_owner('House',null,1,10)"),/chủ trọ/);
  assert.equal((await db.query('select count(*)::int n from properties')).rows[0].n,before);
  assert.equal((await db.query("select has_function_privilege('anon','create_property_with_owner(text,text,int,int)','execute') allowed")).rows[0].allowed,false);
 });
});
await test('focused tenant registry repair works without the combined management migration',async()=>{
 const first=(await db.query('select id from properties')).rows[0].id;
 const second=(await as(owner,"select id from create_property_with_owner('House 2',null,1,10)")).rows[0].id;
 const legacy=(await db.query("insert into tenants(owner_id,full_name) values($1,'Unassigned') returning id",[owner])).rows[0].id;
 const fix=await sql('tenant_registry_fix.sql');
 await db.exec(fix);await db.exec(fix);
 await assert.rejects(as(tenant,'select * from management_tenants($1,0,300,true)',[second]),/quyền/);
 assert.equal((await as(owner,'select id from management_tenants($1,0,300,true)',[second])).rows[0].id,legacy);
 await as(owner,'select management_assign_tenant($1,$2)',[second,legacy]);
 await as(owner,'select management_assign_tenant($1,$2)',[second,legacy]);
 await assert.rejects(as(owner,'select management_assign_tenant($1,$2)',[first,legacy]),/đã được gán/);
 await assert.rejects(as(owner,"select * from management_create_tenant($1,'Bad',null,'ABC',null,null)",[second]),/4 số cuối/);
 const created=(await as(owner,"select id from management_create_tenant($1,'New',null,'1234',null,null)",[second])).rows[0].id;
 assert.deepEqual(new Set((await as(owner,'select id from management_tenants($1)',[second])).rows.map(r=>r.id)),new Set([legacy,created]));
 assert.equal((await as(owner,'select id from management_tenants($1)',[first])).rows.length,0);
 assert.equal((await as(owner,'select id from management_tenants($1,0,300,true)',[second])).rows.length,0);
});
await db.close();
