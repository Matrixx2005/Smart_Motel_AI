import {PGlite} from '@electric-sql/pglite';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';
import assert from 'node:assert/strict';

const read=async name=>readFile(new URL(`../../database/${name}`,import.meta.url),'utf8');
await test('portal messaging upgrade installs missing modules and can be repeated',async()=>{
 const db=new PGlite();
 try {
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
  for(const name of manifest.fresh_install) {
   if (['tenant_portal_v3.sql','invoice_transfer_receipts.sql','tenant_chat.sql','messaging_reliability.sql','in_app_notifications.sql','group_chat.sql'].includes(name)) continue;
   let source=await read(name);
   source=source.replace('create extension if not exists "pgcrypto";','');
   try { await db.exec(source); } catch(error) { throw new Error(`Failed fresh migration ${name}: ${error.message}`,{cause:error}); }
   if(name==='supabase_migration.sql') await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated;grant usage,select on all sequences in schema public to authenticated;');
  }
  await db.exec(await read('tenant_chat.sql'));
  await db.exec(await read('upgrade_portal_messaging.sql'));
  await db.exec(await read('upgrade_portal_messaging.sql'));
  assert.equal((await db.query("select to_regprocedure('public.tenant_request_post_message_once(uuid,text,uuid)') is not null and to_regprocedure('public.tenant_chat_unread(uuid,uuid)') is not null installed")).rows[0].installed,true);
  await db.exec(await read('verify_release.sql'));
  assert.equal((await db.query("select has_function_privilege('anon','tenant_portal_lookup(text,text)','execute') allowed")).rows[0].allowed,false);
 } finally {await db.close();}
});
