-- Apply after in_app_notifications.sql (and upgrade_portal_messaging.sql).
begin;
do $$ begin
  if to_regprocedure('public.app_notification_items(uuid,uuid)') is null then
    raise exception 'MISSING_PREREQUISITE: Run in_app_notifications.sql first.';
  end if;
end $$;
create table if not exists public.property_chat_groups (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  archived boolean not null default false,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
create unique index if not exists property_chat_group_name
  on public.property_chat_groups(property_id,lower(name)) where not archived;
create table if not exists public.property_group_messages (
  seq bigint generated always as identity primary key,
  group_id uuid not null references public.property_chat_groups(id),
  sender_id uuid not null references auth.users(id),
  sender_name text not null,
  sender_role text not null check(sender_role in ('management','tenant')),
  client_id uuid not null,
  body text not null check(char_length(body) between 1 and 4000),
  created_at timestamptz not null default clock_timestamp(),
  unique(sender_id,client_id)
);
create index if not exists property_group_messages_group_seq on public.property_group_messages(group_id,seq desc);
create table if not exists public.property_group_reads (
  group_id uuid not null references public.property_chat_groups(id),
  user_id uuid not null references auth.users(id),
  last_seq bigint not null default 0,
  primary key(group_id,user_id)
);
alter table public.property_chat_groups enable row level security;
alter table public.property_group_messages enable row level security;
alter table public.property_group_reads enable row level security;
revoke all on public.property_chat_groups,public.property_group_messages,public.property_group_reads from public,anon,authenticated;
revoke all on sequence public.property_group_messages_seq_seq from public,anon,authenticated;

create or replace function public.group_chat_property_access(p_property uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
  select auth.uid() is not null and exists(select 1 from public.properties p where p.id=p_property and p.deleted_at is null
    and (public.is_property_manager_or_owner(p.id) or exists(
      select 1 from public.contracts c join public.rooms r on r.id=c.room_id
      where r.property_id=p.id and public.tenant_can_access(c.id))));
$$;
create or replace function public.group_chat_can_read(p_group uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
  select exists(select 1 from public.property_chat_groups g
    where g.id=p_group and public.group_chat_property_access(g.property_id));
$$;
create or replace function public.group_chat_scope(p_property_id uuid,p_contract_id uuid)
returns uuid language plpgsql stable security definer set search_path=public,pg_temp as $$
declare house uuid;
begin
  if auth.uid() is null or ((p_property_id is null)=(p_contract_id is null)) then
    raise exception 'Bạn không có quyền xem nhóm này.' using errcode='42501';
  end if;
  if p_property_id is not null then
    if not coalesce(public.is_property_manager_or_owner(p_property_id),false) then
      raise exception 'Bạn không có quyền xem nhóm này.' using errcode='42501';
    end if;
    house:=p_property_id;
  else
    if not coalesce(public.tenant_can_access(p_contract_id),false) then
      raise exception 'Bạn không có quyền xem nhóm này.' using errcode='42501';
    end if;
    house:=public.get_contract_property(p_contract_id);
  end if;
  if not public.group_chat_property_access(house) then
    raise exception 'Bạn không có quyền xem nhóm này.' using errcode='42501';
  end if;
  return house;
end $$;

create or replace function public.group_chat_create(p_property_id uuid,p_name text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare result uuid;
begin
  if public.group_chat_scope(p_property_id,null) is null then raise exception 'Không tìm thấy nhà trọ.'; end if;
  perform 1 from public.properties where id=p_property_id for update;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'Tên nhóm cần từ 1 đến 80 ký tự.'; end if;
  if (select count(*) from public.property_chat_groups where property_id=p_property_id and not archived)>=20 then
    raise exception 'Mỗi nhà trọ có tối đa 20 nhóm đang hoạt động.'; end if;
  insert into public.property_chat_groups(property_id,name,created_by)
    values(p_property_id,btrim(p_name),auth.uid()) returning id into result;
  return result;
exception when unique_violation then raise exception 'Tên nhóm này đã được sử dụng. Hãy chọn tên khác.';
end $$;
create or replace function public.group_chat_archive(p_group_id uuid,p_archived boolean)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare house uuid;
begin
  select property_id into house from public.property_chat_groups where id=p_group_id;
  if house is null or public.group_chat_scope(house,null) is null then raise exception 'Bạn không có quyền sửa nhóm này.' using errcode='42501'; end if;
  perform 1 from public.properties where id=house for update;
  if p_archived is null then raise exception 'Trạng thái nhóm chưa hợp lệ.'; end if;
  if not p_archived and (select count(*) from public.property_chat_groups where property_id=house and not archived and id<>p_group_id)>=20 then
    raise exception 'Mỗi nhà trọ có tối đa 20 nhóm đang hoạt động.'; end if;
  update public.property_chat_groups set archived=p_archived where id=p_group_id;
exception when unique_violation then raise exception 'Một nhóm đang hoạt động đã dùng tên này.';
end $$;
create or replace function public.group_chat_rename(p_group_id uuid,p_name text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare house uuid;
begin
  select property_id into house from public.property_chat_groups where id=p_group_id;
  if house is null or public.group_chat_scope(house,null) is null then raise exception 'Bạn không có quyền sửa nhóm này.' using errcode='42501'; end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 80 then
    raise exception 'Tên nhóm cần từ 1 đến 80 ký tự.'; end if;
  update public.property_chat_groups set name=btrim(p_name) where id=p_group_id;
exception when unique_violation then raise exception 'Tên nhóm này đã được sử dụng. Hãy chọn tên khác.';
end $$;

create or replace function public.group_chat_list(p_property_id uuid default null,p_contract_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare house uuid:=public.group_chat_scope(p_property_id,p_contract_id);
begin
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.archived,x.last_at desc nulls last,x.name,x.id) from (
    select g.id,g.name,g.archived,g.created_at,
      public.is_property_manager_or_owner(house) as can_manage,
      m.body as last_body,m.created_at as last_at,
      (select count(*) from public.property_group_messages msg where msg.group_id=g.id and msg.sender_id<>auth.uid()
        and msg.seq>coalesce((select last_seq from public.property_group_reads rd where rd.group_id=g.id and rd.user_id=auth.uid()),0)) as unread
    from public.property_chat_groups g left join lateral (
      select body,created_at from public.property_group_messages where group_id=g.id order by seq desc limit 1
    ) m on true where g.property_id=house
    order by g.archived,m.created_at desc nulls last,g.created_at desc,g.id limit 100
  ) x),'[]'::jsonb);
end $$;
create or replace function public.group_chat_history(p_group_id uuid,p_before bigint default null,p_after bigint default null)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare messages jsonb; minimum bigint; more boolean; active boolean;
begin
  if not public.group_chat_can_read(p_group_id) then raise exception 'Bạn không còn quyền truy cập nhóm này.' using errcode='42501'; end if;
  if p_before is not null and p_after is not null then raise exception 'Thông tin tải tin nhắn chưa hợp lệ.'; end if;
  select not archived into active from public.property_chat_groups where id=p_group_id;
  if p_after is not null then
    select coalesce(jsonb_agg(to_jsonb(x) order by seq),'[]') into messages from (
      select * from public.property_group_messages where group_id=p_group_id and seq>p_after order by seq limit 40
    ) x;
  else
    select coalesce(jsonb_agg(to_jsonb(x) order by seq),'[]'),min(seq) into messages,minimum from (
      select * from public.property_group_messages where group_id=p_group_id and (p_before is null or seq<p_before)
      order by seq desc limit 40
    ) x;
  end if;
  select exists(select 1 from public.property_group_messages where group_id=p_group_id and seq<minimum) into more;
  return jsonb_build_object('messages',messages,'has_older',more,'can_send',active);
end $$;
create or replace function public.group_chat_send(p_group_id uuid,p_client_id uuid,p_body text)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare message public.property_group_messages; g public.property_chat_groups; who text; role_name text;
begin
  select * into g from public.property_chat_groups where id=p_group_id for update;
  if not public.group_chat_can_read(p_group_id) then raise exception 'Bạn không còn quyền truy cập nhóm này.' using errcode='42501'; end if;
  if p_client_id is null or p_body is null or char_length(btrim(p_body)) not between 1 and 4000 then
    raise exception 'Nội dung tin nhắn cần từ 1 đến 4.000 ký tự.'; end if;
  select * into message from public.property_group_messages where sender_id=auth.uid() and client_id=p_client_id;
  if found then
    if message.group_id<>p_group_id or message.body<>btrim(p_body) then raise exception 'Nội dung lượt gửi đã thay đổi. Hãy thử lại với lượt gửi mới.'; end if;
    return to_jsonb(message);
  end if;
  if g.archived then raise exception 'Nhóm đã được lưu trữ. Bạn chỉ có thể xem lịch sử.'; end if;
  if (select count(*) from public.property_group_messages where sender_id=auth.uid() and created_at>clock_timestamp()-interval '1 minute')>=30 then
    raise exception 'Bạn đang gửi quá nhanh. Vui lòng đợi một phút.'; end if;
  if public.is_property_manager_or_owner(g.property_id) then
    role_name:='management';
    select coalesce(nullif(full_name,''),'Chủ trọ / quản lý') into who from public.users where id=auth.uid();
  else
    role_name:='tenant';
    select t.full_name||' · Phòng '||r.code into who from public.tenant_login_grants grant_row
      join public.tenants t on t.id=grant_row.tenant_id
      join public.contracts c on c.id=grant_row.contract_id join public.rooms r on r.id=c.room_id
      where grant_row.user_id=auth.uid() and not grant_row.revoked and r.property_id=g.property_id
        and public.tenant_can_access(c.id) and t.deleted_at is null
        and exists(select 1 from public.contract_tenants ct where ct.contract_id=c.id and ct.tenant_id=t.id and ct.moved_out_at is null
          and (ct.moved_in_at is null or ct.moved_in_at<=current_date))
      order by grant_row.created_at limit 1;
  end if;
  insert into public.property_group_messages(group_id,sender_id,sender_name,sender_role,client_id,body)
    values(p_group_id,auth.uid(),coalesce(who,'Người dùng'),role_name,p_client_id,btrim(p_body)) returning * into message;
  return to_jsonb(message);
end $$;
create or replace function public.group_chat_mark_read(p_group_id uuid,p_last_seq bigint)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare value bigint;
begin
  if not public.group_chat_can_read(p_group_id) then raise exception 'Bạn không còn quyền truy cập nhóm này.' using errcode='42501'; end if;
  select coalesce(max(seq),0) into value from public.property_group_messages where group_id=p_group_id and seq<=p_last_seq;
  insert into public.property_group_reads(group_id,user_id,last_seq) values(p_group_id,auth.uid(),value)
    on conflict(group_id,user_id) do update set last_seq=greatest(property_group_reads.last_seq,excluded.last_seq);
end $$;
create or replace function public.group_chat_unread(p_property_id uuid default null,p_contract_id uuid default null)
returns bigint language plpgsql stable security definer set search_path=public,pg_temp as $$
declare house uuid:=public.group_chat_scope(p_property_id,p_contract_id);
begin
  return (select count(*) from public.property_group_messages m join public.property_chat_groups g on g.id=m.group_id
    left join public.property_group_reads r on r.group_id=g.id and r.user_id=auth.uid()
    where g.property_id=house and m.sender_id<>auth.uid() and m.seq>coalesce(r.last_seq,0));
end $$;

revoke all on function public.group_chat_property_access(uuid),public.group_chat_can_read(uuid),public.group_chat_scope(uuid,uuid) from public,anon,authenticated;
revoke all on function public.group_chat_create(uuid,text),public.group_chat_archive(uuid,boolean),public.group_chat_rename(uuid,text),public.group_chat_list(uuid,uuid),
  public.group_chat_history(uuid,bigint,bigint),public.group_chat_send(uuid,uuid,text),public.group_chat_mark_read(uuid,bigint),public.group_chat_unread(uuid,uuid) from public,anon;
grant execute on function public.group_chat_create(uuid,text),public.group_chat_archive(uuid,boolean),public.group_chat_rename(uuid,text),public.group_chat_list(uuid,uuid),
  public.group_chat_history(uuid,bigint,bigint),public.group_chat_send(uuid,uuid,text),public.group_chat_mark_read(uuid,bigint),public.group_chat_unread(uuid,uuid) to authenticated;

create or replace function public.group_chat_notification_items(p_property_id uuid,p_contract_id uuid)
returns table(id text,title text,body text,kind text,target_id uuid,contract_id uuid,created_at timestamptz,payload jsonb)
language plpgsql stable security definer set search_path=public,pg_temp as $$
declare house uuid;
begin
  if p_property_id is not null and not coalesce(public.is_property_manager_or_owner(p_property_id),false) then return; end if;
  house:=public.group_chat_scope(p_property_id,p_contract_id);
  return query select 'group:'||g.id||':'||m.seq,'Nhóm chung có tin nhắn mới',g.name||' · '||left(m.body,200),
    'group_chat',g.id,coalesce(p_contract_id,g.id),m.created_at,jsonb_build_object('group_name',g.name)
    from public.property_chat_groups g join lateral (
      select msg.* from public.property_group_messages msg where msg.group_id=g.id and msg.sender_id<>auth.uid()
        and msg.seq>coalesce((select rd.last_seq from public.property_group_reads rd where rd.group_id=g.id and rd.user_id=auth.uid()),0)
      order by msg.seq desc limit 1
    ) m on true where g.property_id=house;
end $$;
revoke all on function public.group_chat_notification_items(uuid,uuid) from public,anon,authenticated;
create or replace function public.app_notifications(p_property_id uuid default null,p_contract_id uuid default null)
returns jsonb language sql stable security definer set search_path=public,pg_temp as $$
  with events as (
    select * from public.app_notification_items(p_property_id,p_contract_id)
    union all select * from public.group_chat_notification_items(p_property_id,p_contract_id)
  ), items as (
    select n.*,r.read_at is not null as is_read from events n
    left join public.app_notification_reads r on r.user_id=auth.uid() and r.notification_id=n.id
  ) select jsonb_build_object('unread_count',(select count(*) from items where not is_read),
    'items',coalesce((select jsonb_agg(to_jsonb(recent) order by recent.is_read,recent.created_at desc,recent.id)
      from (select * from items order by is_read,created_at desc,id limit 100) recent),'[]'::jsonb));
$$;
create or replace function public.app_notifications_mark_read(p_property_id uuid default null,p_contract_id uuid default null,p_id text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if p_id is not null and not exists(
    select 1 from (select * from public.app_notification_items(p_property_id,p_contract_id)
      union all select * from public.group_chat_notification_items(p_property_id,p_contract_id)) n where n.id=p_id
  ) then raise exception 'Thông báo không còn khả dụng.' using errcode='42501'; end if;
  insert into public.app_notification_reads(user_id,notification_id)
    select auth.uid(),n.id from (select * from public.app_notification_items(p_property_id,p_contract_id)
      union all select * from public.group_chat_notification_items(p_property_id,p_contract_id)) n
    where p_id is null or n.id=p_id on conflict do nothing;
end $$;
revoke all on function public.app_notifications(uuid,uuid),public.app_notifications_mark_read(uuid,uuid,text) from public,anon;
grant execute on function public.app_notifications(uuid,uuid),public.app_notifications_mark_read(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
