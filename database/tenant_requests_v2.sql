-- Run LAST, after tenant_portal_requests.sql and tenant_portal_extras.sql.
-- Transactional, re-runnable. Existing requests and their single photos survive.
begin;

alter table public.tenant_requests
  add column if not exists client_request_id uuid,
  add column if not exists sender_name text,
  add column if not exists resolved_at timestamptz,
  add column if not exists updated_by uuid references public.users(id);
create unique index if not exists tenant_requests_idempotency_idx
  on public.tenant_requests(contract_id, client_request_id) where client_request_id is not null;
create index if not exists tenant_requests_status_created_idx
  on public.tenant_requests(status, created_at desc, id);

create table if not exists public.tenant_request_photos (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.tenant_requests(id) on delete cascade,
  storage_path text not null,
  position smallint not null check (position between 0 and 4),
  unique(request_id, storage_path), unique(request_id, position)
);
insert into public.tenant_request_photos(request_id, storage_path, position)
select id, photo_path, 0 from public.tenant_requests where nullif(photo_path, '') is not null
on conflict do nothing;

create table if not exists public.tenant_request_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.tenant_requests(id) on delete cascade,
  actor_name text not null,
  old_status public.tenant_request_status,
  new_status public.tenant_request_status not null,
  reply_changed boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists tenant_request_events_request_idx
  on public.tenant_request_events(request_id, created_at desc);

-- Opaque random object paths are upload capabilities, issued only after
-- validating a current occupant. Clients cannot create or modify reservations.
create table if not exists public.tenant_request_upload_batches (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.contracts(id),
  client_request_id uuid not null,
  photo_paths text[] not null default '{}',
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default (clock_timestamp() + interval '30 minutes'),
  submitted_request_id uuid references public.tenant_requests(id),
  unique(contract_id, client_request_id),
  check (cardinality(photo_paths) between 0 and 5)
);
create index if not exists tenant_request_batches_contract_created_idx
  on public.tenant_request_upload_batches(contract_id, created_at desc);

alter table public.tenant_request_photos enable row level security;
alter table public.tenant_request_events enable row level security;
alter table public.tenant_request_upload_batches enable row level security;
revoke all on public.tenant_request_upload_batches from anon, authenticated;
revoke all on public.tenant_request_photos, public.tenant_request_events from anon, authenticated;
grant select on public.tenant_request_photos, public.tenant_request_events to authenticated;
grant all on public.tenant_request_upload_batches to service_role;
drop policy if exists tenant_request_photos_read on public.tenant_request_photos;
create policy tenant_request_photos_read on public.tenant_request_photos for select to authenticated
  using (exists (select 1 from public.tenant_requests tr where tr.id=request_id));
drop policy if exists tenant_request_events_read on public.tenant_request_events;
create policy tenant_request_events_read on public.tenant_request_events for select to authenticated
  using (exists (select 1 from public.tenant_requests tr where tr.id=request_id));

-- Keep legacy RPCs from bypassing reservations, quota and active-occupant checks.
revoke execute on function public.tenant_portal_submit_request(text,text,text,text,text) from public, anon, authenticated;
do $$ begin
  if to_regprocedure('public.tenant_portal_submit_request(text,text,text,text)') is not null then
    execute 'revoke execute on function public.tenant_portal_submit_request(text,text,text,text) from public, anon, authenticated';
  end if;
end $$;

create or replace function public.tenant_request_verify_occupant(
  p_contract_id uuid, p_room_code text, p_phone text, p_for_write boolean default true
) returns text language plpgsql stable security definer set search_path=public as $$
declare v_name text;
begin
  select t.full_name into v_name
  from public.contracts c join public.rooms r on r.id=c.room_id
  join public.properties p on p.id=r.property_id
  join public.contract_tenants ct on ct.contract_id=c.id
  join public.tenants t on t.id=ct.tenant_id
  where c.id=p_contract_id and upper(trim(r.code))=upper(trim(p_room_code))
    and nullif(trim(p_phone),'') is not null and trim(t.phone)=trim(p_phone)
    and ct.moved_out_at is null and (ct.moved_in_at is null or ct.moved_in_at<=current_date)
    and t.deleted_at is null and r.deleted_at is null and p.deleted_at is null
    and (not p_for_write or (c.status='active' and p.tenant_portal_allow_requests))
  limit 1;
  if v_name is null then
    raise exception using errcode='P0001', message='Không thể gửi/xem yêu cầu: kiểm tra hợp đồng, số điện thoại hoặc liên hệ chủ nhà trọ.';
  end if;
  return v_name;
end $$;
revoke all on function public.tenant_request_verify_occupant(uuid,text,text,boolean) from public, anon, authenticated;

create or replace function public.tenant_portal_begin_request(
  p_contract_id uuid, p_room_code text, p_phone text, p_client_request_id uuid,
  p_extensions text[] default '{}'
) returns jsonb language plpgsql security definer set search_path=public as $$
declare b public.tenant_request_upload_batches; v_id uuid; v_paths text[]='{}'; v_ext text;
begin
  perform public.tenant_request_verify_occupant(p_contract_id,p_room_code,p_phone,true);
  if p_client_request_id is null or p_extensions is null or cardinality(p_extensions)>5 then
    raise exception 'Mỗi yêu cầu được đính kèm tối đa 5 ảnh.';
  end if;
  foreach v_ext in array p_extensions loop
    if v_ext is null or v_ext not in ('jpg','png','webp') then raise exception 'Chỉ nhận ảnh JPG, PNG hoặc WebP.'; end if;
  end loop;
  perform pg_advisory_xact_lock(hashtextextended('tenant-request:'||p_contract_id::text,0));
  select id into v_id from public.tenant_requests
    where contract_id=p_contract_id and client_request_id=p_client_request_id;
  if v_id is not null then return jsonb_build_object('already_submitted',true,'request_id',v_id); end if;
  select * into b from public.tenant_request_upload_batches
    where contract_id=p_contract_id and client_request_id=p_client_request_id;
  if b.id is not null then
    if b.expires_at<=clock_timestamp() then raise exception 'Phiên gửi đã hết hạn. Hãy tạo lượt gửi mới.'; end if;
    if cardinality(b.photo_paths)<>cardinality(p_extensions) then raise exception 'Ảnh đã thay đổi. Hãy tạo lượt gửi mới.'; end if;
  else
    if (select count(*) from public.tenant_request_upload_batches where contract_id=p_contract_id and created_at>clock_timestamp()-interval '1 hour')>=10
       or (select count(*) from public.tenant_request_upload_batches where contract_id=p_contract_id and created_at>clock_timestamp()-interval '1 day')>=30 then
      raise exception 'Bạn đã gửi quá nhiều yêu cầu. Vui lòng thử lại sau.';
    end if;
    foreach v_ext in array p_extensions loop
      v_paths=array_append(v_paths,'evidence/'||gen_random_uuid()::text||'.'||v_ext);
    end loop;
    insert into public.tenant_request_upload_batches(contract_id,client_request_id,photo_paths)
      values(p_contract_id,p_client_request_id,v_paths) returning * into b;
  end if;
  return jsonb_build_object('batch_id',b.id,'photo_paths',to_jsonb(b.photo_paths),
    'uploaded_paths',(select coalesce(jsonb_agg(o.name),'[]') from storage.objects o
      where o.bucket_id='tenant-request-photos' and o.name=any(b.photo_paths)));
end $$;
revoke all on function public.tenant_portal_begin_request(uuid,text,text,uuid,text[]) from public;
grant execute on function public.tenant_portal_begin_request(uuid,text,text,uuid,text[]) to anon, authenticated;

create or replace function public.tenant_request_can_upload(p_path text)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.tenant_request_upload_batches b
    where p_path=any(b.photo_paths) and b.expires_at>clock_timestamp() and b.submitted_request_id is null)
$$;
revoke all on function public.tenant_request_can_upload(text) from public;
grant execute on function public.tenant_request_can_upload(text) to anon, authenticated;
drop policy if exists tenant_request_photos_storage_insert on storage.objects;
create policy tenant_request_photos_storage_insert on storage.objects for insert to anon, authenticated
  with check(bucket_id='tenant-request-photos' and public.tenant_request_can_upload(name));

create or replace function public.tenant_request_can_read_photo(p_path text)
returns boolean language plpgsql stable security definer set search_path=public as $$
begin
  return exists(select 1 from public.tenant_request_photos ph
    join public.tenant_requests tr on tr.id=ph.request_id
    where ph.storage_path=p_path and public.is_property_member(public.get_contract_property(tr.contract_id)));
end $$;
revoke all on function public.tenant_request_can_read_photo(text) from public;
grant execute on function public.tenant_request_can_read_photo(text) to anon, authenticated;
drop policy if exists tenant_request_photos_storage_select on storage.objects;
create policy tenant_request_photos_storage_select on storage.objects for select to anon, authenticated
  using(bucket_id='tenant-request-photos' and public.tenant_request_can_read_photo(name));
-- Private, immutable photos: no anonymous UPDATE or DELETE policies.
update storage.buckets set public=false, file_size_limit=5242880,
  allowed_mime_types=array['image/jpeg','image/png','image/webp'] where id='tenant-request-photos';

create or replace function public.tenant_portal_submit_request_v2(
  p_contract_id uuid, p_room_code text, p_phone text, p_client_request_id uuid,
  p_batch_id uuid, p_category text, p_description text
) returns jsonb language plpgsql security definer set search_path=public as $$
declare b public.tenant_request_upload_batches; v_id uuid; v_name text; v_category public.tenant_request_category;
begin
  v_name=public.tenant_request_verify_occupant(p_contract_id,p_room_code,p_phone,true);
  if p_client_request_id is null or char_length(trim(coalesce(p_description,''))) not between 5 and 2000 then
    raise exception 'Nội dung yêu cầu phải từ 5 đến 2.000 ký tự.';
  end if;
  if p_category is null or p_category not in ('repair','complaint','amenity_suggestion','other') then raise exception 'Loại yêu cầu không hợp lệ.'; end if;
  v_category=p_category::public.tenant_request_category;
  perform pg_advisory_xact_lock(hashtextextended('tenant-request:'||p_contract_id::text,0));
  select id into v_id from public.tenant_requests where contract_id=p_contract_id and client_request_id=p_client_request_id;
  if v_id is not null then return jsonb_build_object('ok',true,'request_id',v_id,'message','Yêu cầu đã được gửi thành công.'); end if;
  select * into b from public.tenant_request_upload_batches where id=p_batch_id
    and contract_id=p_contract_id and client_request_id=p_client_request_id for update;
  if b.id is null or b.expires_at<=clock_timestamp() or b.submitted_request_id is not null then
    raise exception 'Phiên gửi đã hết hạn. Hãy tạo lượt gửi mới.';
  end if;
  if (select count(*) from storage.objects o where o.bucket_id='tenant-request-photos' and o.name=any(b.photo_paths)
      and (o.metadata->>'size')::bigint between 1 and 5242880
      and o.metadata->>'mimetype' in ('image/jpeg','image/png','image/webp'))<>cardinality(b.photo_paths) then
    raise exception 'Ảnh chưa tải lên đầy đủ hoặc không hợp lệ. Vui lòng thử gửi lại.';
  end if;
  insert into public.tenant_requests(contract_id,client_request_id,sender_name,category,description,photo_path)
    values(p_contract_id,p_client_request_id,v_name,v_category,trim(p_description),b.photo_paths[1]) returning id into v_id;
  insert into public.tenant_request_photos(request_id,storage_path,position)
    select v_id,p.path,(p.ord-1)::smallint from unnest(b.photo_paths) with ordinality p(path,ord);
  insert into public.tenant_request_events(request_id,actor_name,new_status)
    values(v_id,v_name,'new');
  update public.tenant_request_upload_batches set submitted_request_id=v_id where id=b.id;
  return jsonb_build_object('ok',true,'request_id',v_id,'message','Đã gửi yêu cầu và ảnh minh chứng cho chủ nhà trọ.');
end $$;
revoke all on function public.tenant_portal_submit_request_v2(uuid,text,text,uuid,uuid,text,text) from public;
grant execute on function public.tenant_portal_submit_request_v2(uuid,text,text,uuid,uuid,text,text) to anon, authenticated;

create or replace function public.tenant_request_json(p_id uuid, p_with_events boolean default true)
returns jsonb language sql stable security definer set search_path=public as $$
  select to_jsonb(tr)||jsonb_build_object('room_code',r.code,
    'photo_paths',(select coalesce(jsonb_agg(ph.storage_path order by ph.position),'[]') from public.tenant_request_photos ph where ph.request_id=tr.id),
    'events',case when p_with_events then
      (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]') from
       (select actor_name,old_status,new_status,reply_changed,created_at from public.tenant_request_events where request_id=tr.id order by created_at desc limit 20) e)
      else '[]'::jsonb end)
  from public.tenant_requests tr join public.contracts c on c.id=tr.contract_id join public.rooms r on r.id=c.room_id
  where tr.id=p_id
$$;
revoke all on function public.tenant_request_json(uuid,boolean) from public, anon, authenticated;

create or replace function public.tenant_request_counts(p_property_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
begin
  if not public.is_property_member(p_property_id) then raise exception 'Bạn không có quyền xem yêu cầu của nhà trọ này.'; end if;
  return (select jsonb_build_object('new',count(*) filter(where tr.status='new'),
      'in_progress',count(*) filter(where tr.status='in_progress'),'resolved',count(*) filter(where tr.status='resolved'))
    from public.tenant_requests tr join public.contracts c on c.id=tr.contract_id join public.rooms r on r.id=c.room_id where r.property_id=p_property_id);
end $$;
revoke all on function public.tenant_request_counts(uuid) from public;
grant execute on function public.tenant_request_counts(uuid) to authenticated;

create or replace function public.tenant_requests_list(
  p_property_id uuid,p_status text default null,p_category text default null,
  p_search text default '',p_offset integer default 0,p_limit integer default 20
) returns jsonb language plpgsql stable security definer set search_path=public as $$
declare v_items jsonb; v_total integer;
begin
  if not public.is_property_member(p_property_id) then raise exception 'Bạn không có quyền xem yêu cầu của nhà trọ này.'; end if;
  if p_offset<0 or p_limit not between 1 and 50 or char_length(coalesce(p_search,''))>100 then raise exception 'Bộ lọc không hợp lệ.'; end if;
  select count(*) into v_total from public.tenant_requests tr
    join public.contracts c on c.id=tr.contract_id join public.rooms r on r.id=c.room_id
    where r.property_id=p_property_id and (p_status is null or tr.status::text=p_status)
      and (p_category is null or tr.category::text=p_category)
      and position(lower(trim(coalesce(p_search,''))) in lower(r.code||' '||coalesce(tr.sender_name,'')||' '||tr.description))>0;
  select coalesce(jsonb_agg(public.tenant_request_json(x.id) order by x.rank,x.created_at desc,x.id),'[]') into v_items
    from (select tr.id,tr.created_at,case tr.status when 'new' then 0 when 'in_progress' then 1 else 2 end as rank
      from public.tenant_requests tr join public.contracts c on c.id=tr.contract_id join public.rooms r on r.id=c.room_id
      where r.property_id=p_property_id and (p_status is null or tr.status::text=p_status)
      and (p_category is null or tr.category::text=p_category)
      and position(lower(trim(coalesce(p_search,''))) in lower(r.code||' '||coalesce(tr.sender_name,'')||' '||tr.description))>0
      order by rank,tr.created_at desc,tr.id offset p_offset limit p_limit) x;
  return jsonb_build_object('items',v_items,'total',v_total);
end $$;
revoke all on function public.tenant_requests_list(uuid,text,text,text,integer,integer) from public;
grant execute on function public.tenant_requests_list(uuid,text,text,text,integer,integer) to authenticated;

-- Atomic optimistic updates; omitted fields are never written back from stale UI.
create or replace function public.tenant_request_update(
  p_request_id uuid,p_expected_updated_at timestamptz,p_status text default null,
  p_edit_reply boolean default false,p_reply text default null
) returns jsonb language plpgsql security definer set search_path=public as $$
declare old_row public.tenant_requests; v_status public.tenant_request_status; v_note text; v_actor text;
begin
  select * into old_row from public.tenant_requests where id=p_request_id for update;
  if old_row.id is null or not public.is_property_manager_or_owner(public.get_contract_property(old_row.contract_id)) then
    raise exception 'Bạn không có quyền xử lý yêu cầu này.';
  end if;
  if p_expected_updated_at is null or old_row.updated_at<>p_expected_updated_at then
    raise exception 'Yêu cầu vừa được người khác cập nhật. Hãy đóng hộp thoại và tải lại danh sách.';
  end if;
  if p_status is not null and p_status not in ('in_progress','resolved') then raise exception 'Trạng thái không hợp lệ.'; end if;
  if p_edit_reply and char_length(coalesce(p_reply,''))>2000 then raise exception 'Phản hồi tối đa 2.000 ký tự.'; end if;
  v_status=coalesce(p_status::public.tenant_request_status,old_row.status);
  v_note=case when p_edit_reply then nullif(trim(p_reply),'') else old_row.landlord_note end;
  if old_row.status=v_status and old_row.landlord_note is not distinct from v_note then return jsonb_build_object('ok',true); end if;
  update public.tenant_requests set status=v_status,landlord_note=v_note,updated_by=auth.uid(),
    resolved_at=case when v_status='resolved' then coalesce(resolved_at,clock_timestamp()) else null end
    where id=p_request_id;
  select coalesce(nullif(full_name,''),'Quản lý') into v_actor from public.users where id=auth.uid();
  insert into public.tenant_request_events(request_id,actor_name,old_status,new_status,reply_changed)
    values(p_request_id,coalesce(v_actor,'Quản lý'),old_row.status,v_status,old_row.landlord_note is distinct from v_note);
  return jsonb_build_object('ok',true);
end $$;
revoke all on function public.tenant_request_update(uuid,timestamptz,text,boolean,text) from public;
grant execute on function public.tenant_request_update(uuid,timestamptz,text,boolean,text) to authenticated;
revoke update on public.tenant_requests from authenticated;

-- Ensure each update has a strictly newer version, even within one transaction.
create or replace function public.tenant_request_touch() returns trigger language plpgsql set search_path=public as $$
begin new.updated_at=greatest(clock_timestamp(),old.updated_at+interval '1 microsecond'); return new; end $$;
drop trigger if exists trg_tenant_requests_updated_at on public.tenant_requests;
create trigger trg_tenant_requests_updated_at before update on public.tenant_requests for each row execute function public.tenant_request_touch();

create or replace function public.tenant_portal_request_history(
  p_contract_id uuid,p_room_code text,p_phone text,p_offset integer default 0,p_limit integer default 10
) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_total integer; v_items jsonb; v_can_submit boolean;
begin
  perform public.tenant_request_verify_occupant(p_contract_id,p_room_code,p_phone,false);
  if p_offset<0 or p_limit not between 1 and 20 then raise exception 'Trang không hợp lệ.'; end if;
  select count(*) into v_total from public.tenant_requests where contract_id=p_contract_id;
  select coalesce(jsonb_agg(public.tenant_request_json(x.id,false)-'updated_by'-'sender_name' order by x.created_at desc,x.id),'[]') into v_items
    from (select id,created_at from public.tenant_requests where contract_id=p_contract_id order by created_at desc,id offset p_offset limit p_limit) x;
  select c.status='active' and p.tenant_portal_allow_requests into v_can_submit from public.contracts c
    join public.rooms r on r.id=c.room_id join public.properties p on p.id=r.property_id where c.id=p_contract_id;
  return jsonb_build_object('items',v_items,'total',v_total,'can_submit',v_can_submit);
end $$;
revoke all on function public.tenant_portal_request_history(uuid,text,text,integer,integer) from public;
grant execute on function public.tenant_portal_request_history(uuid,text,text,integer,integer) to anon, authenticated;

-- Only the evidence Edge Function can use this helper. It verifies identity
-- AGAIN and returns only paths attached to the exact verified contract.
create or replace function public.tenant_request_verified_photo_paths(
  p_contract_id uuid,p_room_code text,p_phone text,p_paths text[]
) returns text[] language plpgsql stable security definer set search_path=public as $$
begin
  perform public.tenant_request_verify_occupant(p_contract_id,p_room_code,p_phone,false);
  if p_paths is null or cardinality(p_paths)>5 then raise exception 'Tối đa 5 ảnh mỗi lần.'; end if;
  return (select coalesce(array_agg(distinct ph.storage_path),'{}') from public.tenant_request_photos ph
    join public.tenant_requests tr on tr.id=ph.request_id where tr.contract_id=p_contract_id and ph.storage_path=any(p_paths));
end $$;
revoke all on function public.tenant_request_verified_photo_paths(uuid,text,text,text[]) from public, anon, authenticated;
grant execute on function public.tenant_request_verified_photo_paths(uuid,text,text,text[]) to service_role;

-- Service-only cleanup jobs MUST delete through Storage API before deleting
-- expired batches; never DELETE storage.objects directly (that leaves bytes).
notify pgrst,'reload schema';
commit;
