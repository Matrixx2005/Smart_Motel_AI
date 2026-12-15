import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const read = name => readFile(new URL(`../../database/${name}`, import.meta.url), 'utf8');
const db = new PGlite();
const id = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const owner=id(1), other=id(2), tenant=id(3), staff=id(4), neighbour=id(5);
const property=id(11), otherProperty=id(12), room=id(21), otherRoom=id(22), room2=id(23);
const contract=id(31), otherContract=id(32), contract2=id(33);
const occupant=id(41), occupant2=id(42);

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
// The migration must be safe to re-run.
await db.exec(await read('group_chat.sql'));
await db.exec(`
  insert into auth.users(id,phone,raw_app_meta_data) values
    ('${owner}',null,'{}'),('${other}',null,'{}'),('${staff}',null,'{}'),
    ('${tenant}','84900000001','{"tenant_account":true}'),
    ('${neighbour}','84900000002','{"tenant_account":true}');
  insert into properties(id,name,owner_id) values
    ('${property}','A','${owner}'),('${otherProperty}','B','${other}');
  insert into property_members(property_id,user_id,role) values
    ('${property}','${owner}','owner'),('${otherProperty}','${other}','owner'),
    ('${property}','${staff}','staff');
  insert into rooms(id,property_id,code) values
    ('${room}','${property}','101'),('${room2}','${property}','102'),
    ('${otherRoom}','${otherProperty}','101');
  insert into contracts(id,room_id,start_date,monthly_rent) values
    ('${contract}','${room}',current_date,1000),
    ('${contract2}','${room2}',current_date,1000),
    ('${otherContract}','${otherRoom}',current_date,1000);
  insert into tenants(id,owner_id,full_name,phone) values
    ('${occupant}','${owner}','Binh','0900000001'),
    ('${occupant2}','${owner}','An','0900000002');
  insert into contract_tenants(contract_id,tenant_id,moved_in_at) values
    ('${contract}','${occupant}',current_date),('${contract2}','${occupant2}',current_date);
  insert into tenant_login_accounts(user_id,phone) values
    ('${tenant}','84900000001'),('${neighbour}','84900000002');
  insert into tenant_login_grants(user_id,contract_id,tenant_id,created_by) values
    ('${tenant}','${contract}','${occupant}','${owner}'),
    ('${neighbour}','${contract2}','${occupant2}','${owner}');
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
const list = (user, scope) => rpc(user, 'group_chat_list',
  scope.contract ? [null, scope.contract] : [scope.property, null]);
const send = (user, group, body, attempt=randomUUID()) =>
  rpc(user, 'group_chat_send', [group, attempt, body]);

await test('property group chat', async t => {
  let group;
  await t.test('only management creates groups; names are unique per property', async () => {
    group = await rpc(owner, 'group_chat_create', [property, '  Cả nhà  ']);
    await assert.rejects(rpc(owner, 'group_chat_create', [property, 'cả nhà']), /đã được sử dụng/);
    await assert.rejects(rpc(owner, 'group_chat_create', [property, '   ']), /1 đến 80/);
    for (const user of [tenant, staff, other]) {
      await assert.rejects(rpc(user, 'group_chat_create', [property, 'X']), /quyền/);
    }
    const rows = await list(owner, { property });
    assert.equal(rows.length, 1);
    assert.equal(rows[0].name, 'Cả nhà');
    assert.equal(rows[0].can_manage, true);
  });

  await t.test('every granted tenant of the property shares the group', async () => {
    for (const user of [tenant, neighbour]) {
      const contractId = user === tenant ? contract : contract2;
      const rows = await list(user, { contract: contractId });
      assert.equal(rows.length, 1);
      assert.equal(rows[0].can_manage, false);
    }
    await send(owner, group, 'Chào mọi người');
    const fromTenant = await send(tenant, group, 'Chào chủ nhà');
    assert.equal(fromTenant.sender_role, 'tenant');
    assert.equal(fromTenant.sender_name, 'Binh · Phòng 101');
    const history = await rpc(neighbour, 'group_chat_history', [group]);
    assert.deepEqual(history.messages.map(m => m.body), ['Chào mọi người', 'Chào chủ nhà']);
    assert.equal(history.can_send, true);
  });

  await t.test('outsiders, staff and other contracts are rejected', async () => {
    for (const user of [other, staff]) {
      await assert.rejects(rpc(user, 'group_chat_history', [group]), /quyền/);
      await assert.rejects(send(user, group, 'Không được'), /quyền/);
    }
    await assert.rejects(list(tenant, { contract: otherContract }), /quyền/);
    await assert.rejects(list(tenant, { property }), /quyền/);
    await assert.rejects(as(tenant, 'select * from property_group_messages'), /permission denied/);
    await assert.rejects(as(null, 'select group_chat_history($1)', [group], 'anon'), /permission denied/);
  });

  await t.test('retries are idempotent and changed retries are rejected', async () => {
    const attempt = randomUUID();
    const first = await send(neighbour, group, 'Mai cắt nước', attempt);
    const again = await send(neighbour, group, 'Mai cắt nước', attempt);
    assert.equal(first.seq, again.seq);
    await assert.rejects(send(neighbour, group, 'Nội dung khác', attempt), /đã thay đổi/);
  });

  await t.test('unread counts exclude own messages and clear after reading', async () => {
    assert.equal(Number(await rpc(owner, 'group_chat_unread', [property, null])), 2);
    assert.equal(Number(await rpc(tenant, 'group_chat_unread', [null, contract])), 2);
    const history = await rpc(owner, 'group_chat_history', [group]);
    await rpc(owner, 'group_chat_mark_read', [group, history.messages.at(-1).seq]);
    assert.equal(Number(await rpc(owner, 'group_chat_unread', [property, null])), 0);
    const notices = await rpc(tenant, 'app_notifications', [null, contract]);
    assert.ok(notices.items.some(n => n.kind === 'group_chat' && n.target_id === group));
  });

  await t.test('management renames and archives; archived groups are read-only', async () => {
    await assert.rejects(rpc(tenant, 'group_chat_rename', [group, 'Hack']), /quyền/);
    await rpc(owner, 'group_chat_rename', [group, 'Thông báo chung']);
    assert.equal((await list(tenant, { contract }))[0].name, 'Thông báo chung');
    await assert.rejects(rpc(tenant, 'group_chat_archive', [group, true]), /quyền/);
    await rpc(owner, 'group_chat_archive', [group, true]);
    await assert.rejects(send(tenant, group, 'Còn ai không?'), /lưu trữ/);
    assert.equal((await rpc(tenant, 'group_chat_history', [group])).can_send, false);
    const replacement = await rpc(owner, 'group_chat_create', [property, 'Thông báo chung']);
    await assert.rejects(rpc(owner, 'group_chat_archive', [group, false]), /đã dùng tên này/);
    await rpc(owner, 'group_chat_rename', [replacement, 'Nhóm mới']);
    await rpc(owner, 'group_chat_archive', [group, false]);
    assert.equal((await send(tenant, group, 'Đã mở lại')).body, 'Đã mở lại');
  });

  await t.test('tenants lose access when their grant is revoked', async () => {
    await db.exec(`update tenant_login_grants set revoked=true where user_id='${neighbour}'`);
    await assert.rejects(rpc(neighbour, 'group_chat_history', [group]), /quyền/);
    await assert.rejects(list(neighbour, { contract: contract2 }), /quyền/);
  });
});
await db.close();
