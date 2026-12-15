import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const read = name => readFile(new URL(`../../database/${name}`, import.meta.url), 'utf8');
const db = new PGlite();
const id = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const owner=id(1), other=id(2), tenant=id(3), staff=id(4);
const property=id(11), otherProperty=id(12), room=id(21), otherRoom=id(22);
const contract=id(31), otherContract=id(32), occupant=id(41);

await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create schema auth; create schema storage;
  create function auth.uid() returns uuid language sql stable as
    $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
  create table auth.users(id uuid primary key,email text,phone text,
    raw_user_meta_data jsonb default '{}',raw_app_meta_data jsonb default '{}');
  create table storage.buckets(id text primary key,name text,public boolean,
    file_size_limit bigint,allowed_mime_types text[]);
  create table storage.objects(id uuid primary key default gen_random_uuid(),
    bucket_id text,name text,metadata jsonb,unique(bucket_id,name));
  alter table storage.objects enable row level security;
  create function storage.foldername(text) returns text[] language sql as
    $$select (string_to_array($1,'/'))[1:array_length(string_to_array($1,'/'),1)-1]$$;
  grant usage on schema public,auth,storage to anon,authenticated,service_role;
`);
const manifest = JSON.parse(await read('migration_manifest.json'));
for (const file of manifest.fresh_install) {
  await db.exec((await read(file)).replace('create extension if not exists "pgcrypto";', ''));
  if (file === 'supabase_migration.sql') {
    await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;');
  }
}
await db.exec(await read('tenant_chat.sql'));
await db.exec(`
  insert into auth.users(id,phone,raw_app_meta_data) values
    ('${owner}',null,'{}'),('${other}',null,'{}'),('${staff}',null,'{}'),
    ('${tenant}','84900000001','{"tenant_account":true}');
  insert into properties(id,name,owner_id) values
    ('${property}','A','${owner}'),('${otherProperty}','B','${other}');
  insert into property_members(property_id,user_id,role) values
    ('${property}','${owner}','owner'),('${otherProperty}','${other}','owner'),
    ('${property}','${staff}','staff');
  insert into rooms(id,property_id,code) values
    ('${room}','${property}','101'),('${otherRoom}','${otherProperty}','101');
  insert into contracts(id,room_id,start_date,monthly_rent) values
    ('${contract}','${room}',current_date,1000),
    ('${otherContract}','${otherRoom}',current_date,1000);
  insert into tenants(id,owner_id,full_name,phone) values
    ('${occupant}','${owner}','Binh','0900000001');
  insert into contract_tenants(contract_id,tenant_id,moved_in_at)
    values('${contract}','${occupant}',current_date);
  insert into tenant_login_accounts(user_id,phone) values('${tenant}','84900000001');
  insert into tenant_login_grants(user_id,contract_id,tenant_id,created_by)
    values('${tenant}','${contract}','${occupant}','${owner}');
`);
async function as(user, sql, args=[], role='authenticated') {
  await db.exec(`set role ${role}`);
  try {
    await db.query("select set_config('request.jwt.claim.sub',$1,false)", [user ?? '']);
    return await db.query(sql, args);
  } finally { await db.exec('reset role'); }
}
async function rpc(user, name, args) {
  return (await as(user, `select ${name}(${args.map((_,i)=>`$${i+1}`).join(',')}) v`, args)).rows[0].v;
}
const send = (user, body, attempt=randomUUID(), target=contract) =>
  rpc(user, 'tenant_chat_send', [target, attempt, body]);

await test('chat authorization, retries, pagination and read state', async t => {
  await t.test('only owner and granted occupant access the same contract', async () => {
    await send(owner, 'Welcome');
    const message = await send(tenant, 'Hello');
    assert.equal(message.sender_role, 'tenant');
    assert.equal(message.sender_name, 'Binh');
    for (const user of [other, staff]) {
      await assert.rejects(rpc(user,'tenant_chat_history',[contract]), /quyền/);
      await assert.rejects(send(user,'Forbidden'), /quyền/);
    }
    await assert.rejects(send(tenant,'Wrong room',randomUUID(),otherContract), /quyền/);
    await assert.rejects(as(null,'select tenant_chat_history($1)',[contract],'anon'), /permission denied/);
    await assert.rejects(as(tenant,'select * from tenant_chat_messages'), /permission denied/);
    await assert.rejects(as(owner,'delete from tenant_chat_messages'), /permission denied/);
    await assert.rejects(rpc(tenant,'tenant_chat_conversations',[property]), /quyền/);
  });
  await t.test('retry returns one row and rejects changed retry content', async () => {
    const attempt=randomUUID();
    const first=await send(owner,'Retry',attempt);
    const again=await send(owner,'Retry',attempt);
    assert.equal(first.seq,again.seq);
    await assert.rejects(send(owner,'Changed',attempt),/thay đổi/);
    await assert.rejects(send(owner,' '),/Nội dung/);
    await assert.rejects(send(owner,'x'.repeat(4001)),/Nội dung/);
  });
  await t.test('read marker is per user and never decreases', async () => {
    assert.equal(await rpc(owner,'tenant_chat_unread',[contract,null]),1);
    assert.equal(await rpc(owner,'tenant_chat_unread',[null,property]),1);
    assert.equal(await rpc(tenant,'tenant_chat_unread',[contract,null]),2);
    await assert.rejects(rpc(tenant,'tenant_chat_unread',[otherContract,null]),/quyền/);
    await assert.rejects(rpc(tenant,'tenant_chat_unread',[null,property]),/quyền/);
    await assert.rejects(rpc(staff,'tenant_chat_unread',[null,property]),/quyền/);
    await assert.rejects(rpc(other,'tenant_chat_unread',[null,property]),/quyền/);
    const rows=await rpc(owner,'tenant_chat_conversations',[property]);
    assert.equal(rows[0].unread,1);
    const history=await rpc(owner,'tenant_chat_history',[contract]);
    await rpc(owner,'tenant_chat_mark_read',[contract,history.messages.at(-1).seq]);
    await rpc(owner,'tenant_chat_mark_read',[contract,0]);
    assert.equal((await rpc(owner,'tenant_chat_conversations',[property]))[0].unread,0);
    assert.equal(await rpc(owner,'tenant_chat_unread',[contract,null]),0);
    assert.equal(await rpc(tenant,'tenant_chat_unread',[contract,null]),2);
    assert.equal((await rpc(other,'tenant_chat_conversations',[otherProperty]))[0].unread,0);
  });
  await t.test('support replies are idempotent after a lost response, including a later resolution', async () => {
    const request=randomUUID(), attempt=randomUUID();
    await db.query("insert into tenant_requests(id,contract_id,description) values($1,$2,'Repair request')",[request,contract]);
    const first=await rpc(tenant,'tenant_request_post_message_once',[request,'Please check',attempt]);
    const retry=await rpc(tenant,'tenant_request_post_message_once',[request,'Please check',attempt]);
    assert.equal(first,retry);
    assert.equal((await db.query('select count(*)::int n from tenant_request_messages where request_id=$1',[request])).rows[0].n,1);
    await assert.rejects(rpc(tenant,'tenant_request_post_message_once',[request,'Changed',attempt]),/thay đổi/);
    await assert.rejects(rpc(other,'tenant_request_post_message_once',[request,'Forbidden',randomUUID()]),/quyền/);
    await assert.rejects(rpc(staff,'tenant_request_post_message_once',[request,'Forbidden',randomUUID()]),/quyền/);
    await db.query("update tenant_requests set status='resolved' where id=$1",[request]);
    assert.equal(await rpc(tenant,'tenant_request_post_message_once',[request,'Please check',attempt]),first);
    await assert.rejects(rpc(tenant,'tenant_request_post_message_once',[request,'New',randomUUID()]),/xử lý xong/);
    await rpc(owner,'tenant_request_post_message_once',[request,'Resolved',randomUUID()]);
    // Original callers still use the two-argument entry point.
    await rpc(owner,'tenant_request_post_message',[request,'Legacy reply']);
    await db.exec(await read('messaging_reliability.sql'));
    assert.equal((await db.query('select count(*)::int n from tenant_request_messages where request_id=$1',[request])).rows[0].n,3);
  });
  await t.test('history pages have stable ascending cursors without duplicates', async () => {
    // Seed old messages to exercise pagination without exceeding the send limit.
    await db.query(`insert into tenant_chat_messages(contract_id,sender_id,sender_name,sender_role,client_id,body,created_at)
      select $1,$2,'Owner','management',gen_random_uuid(),'Old '||n,now()-interval '2 minutes'
      from generate_series(1,45) n`,[contract,owner]);
    const recent=await rpc(tenant,'tenant_chat_history',[contract]);
    assert.equal(recent.messages.length,40);
    assert.equal(recent.has_older,true);
    const old=await rpc(tenant,'tenant_chat_history',[contract,recent.messages[0].seq]);
    assert.equal(old.has_older,false);
    assert.ok(old.messages.every(m=>m.seq<recent.messages[0].seq));
    const incoming=await send(owner,'New');
    const delta=await rpc(tenant,'tenant_chat_history',[contract,null,recent.messages.at(-1).seq]);
    assert.deepEqual(delta.messages.map(m=>m.seq),[incoming.seq]);
  });
  await t.test('revocation and contract end deny subsequent requests', async () => {
    await db.query('update tenant_login_grants set revoked=true where user_id=$1',[tenant]);
    await assert.rejects(rpc(tenant,'tenant_chat_history',[contract]),/quyền/);
    await assert.rejects(rpc(tenant,'tenant_chat_unread',[contract,null]),/quyền/);
    await assert.rejects(send(tenant,'After revoke'),/quyền/);
    await db.query('update tenant_login_grants set revoked=false where user_id=$1',[tenant]);
    await db.query("update contracts set status='ended' where id=$1",[contract]);
    await assert.rejects(rpc(tenant,'tenant_chat_history',[contract]),/quyền/);
    await assert.rejects(send(owner,'After end'),/kết thúc/);
    const history=await rpc(owner,'tenant_chat_history',[contract]);
    assert.equal(history.can_send,false);
    assert.ok(history.messages.length>0);
  });
});
await db.close();
