-- Run after tenant_accounts.sql. Chat is shared by occupants of the same contract.
begin;

create table if not exists public.tenant_chat_messages (
  seq bigint generated always as identity primary key,
  contract_id uuid not null references public.contracts(id),
  sender_id uuid not null references auth.users(id),
  sender_name text not null,
  sender_role text not null check (sender_role in ('management','tenant')),
  client_id uuid not null,
  body text not null check (char_length(body) between 1 and 4000),
  created_at timestamptz not null default clock_timestamp(),
  unique(sender_id,client_id)
);
create index if not exists tenant_chat_contract_seq
  on public.tenant_chat_messages(contract_id,seq desc);
create table if not exists public.tenant_chat_reads (
  contract_id uuid not null references public.contracts(id),
  user_id uuid not null references auth.users(id),
  last_seq bigint not null default 0,
  primary key(contract_id,user_id)
);
alter table public.tenant_chat_messages enable row level security;
alter table public.tenant_chat_reads enable row level security;
revoke all on public.tenant_chat_messages,public.tenant_chat_reads from public,anon,authenticated;
revoke all on sequence public.tenant_chat_messages_seq_seq from public,anon,authenticated;

create or replace function public.tenant_chat_can_read(p_contract_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select auth.uid() is not null and exists (
    select 1 from contracts c join rooms r on r.id=c.room_id
    join properties p on p.id=r.property_id
    where c.id=p_contract_id and r.deleted_at is null and p.deleted_at is null
      and (is_property_manager_or_owner(p.id) or tenant_can_access(c.id))
  )
$$;
revoke all on function public.tenant_chat_can_read(uuid) from public,anon,authenticated;

create or replace function public.tenant_chat_conversations(p_property_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
begin
  if not coalesce(is_property_manager_or_owner(p_property_id),false) then
    raise exception 'Bạn không có quyền xem tin nhắn của nhà trọ này.';
  end if;
  return (
    select coalesce(jsonb_agg(row_data order by last_at desc nulls last,room_code,contract_id),'[]')
    from (
      select c.id contract_id,r.code room_code,last_message.created_at last_at,
        jsonb_build_object(
          'contract_id',c.id,'room_code',r.code,'active',c.status='active',
          'tenant_names',(select string_agg(t.full_name,', ' order by t.full_name)
            from contract_tenants ct join tenants t on t.id=ct.tenant_id
            where ct.contract_id=c.id and ct.moved_out_at is null and t.deleted_at is null),
          'last_body',last_message.body,'last_at',last_message.created_at,
          'unread',(select count(*) from tenant_chat_messages m
            where m.contract_id=c.id and m.sender_id<>auth.uid()
              and m.seq>coalesce((select last_seq from tenant_chat_reads
                where contract_id=c.id and user_id=auth.uid()),0))
        ) row_data
      from contracts c join rooms r on r.id=c.room_id
      join properties p on p.id=r.property_id
      left join lateral (select body,created_at from tenant_chat_messages
        where contract_id=c.id order by seq desc limit 1) last_message on true
      where r.property_id=p_property_id and r.deleted_at is null and p.deleted_at is null
        and (c.status='active' or last_message.created_at is not null)
    ) conversations
  );
end $$;
revoke all on function public.tenant_chat_conversations(uuid) from public,anon;
grant execute on function public.tenant_chat_conversations(uuid) to authenticated;

create or replace function public.tenant_chat_history(
  p_contract_id uuid,p_before bigint default null,p_after bigint default null
) returns jsonb language plpgsql stable security definer set search_path=public as $$
declare v_messages jsonb; v_more boolean; v_active boolean; v_min bigint;
begin
  if not tenant_chat_can_read(p_contract_id) then
    raise exception 'Bạn không còn quyền truy cập cuộc trò chuyện này.';
  end if;
  if p_before is not null and p_after is not null then
    raise exception 'Thông tin tải tin nhắn chưa hợp lệ.';
  end if;
  select status='active' into v_active from contracts where id=p_contract_id;
  if p_after is not null then
    select coalesce(jsonb_agg(to_jsonb(m) order by seq),'[]') into v_messages
      from (select * from tenant_chat_messages where contract_id=p_contract_id
        and seq>p_after order by seq limit 40) m;
  else
    select coalesce(jsonb_agg(to_jsonb(m) order by seq),'[]'),min(seq)
      into v_messages,v_min
      from (select * from tenant_chat_messages where contract_id=p_contract_id
        and (p_before is null or seq<p_before) order by seq desc limit 40) m;
  end if;
  select exists(select 1 from tenant_chat_messages
    where contract_id=p_contract_id and seq<v_min) into v_more;
  return jsonb_build_object('messages',v_messages,'has_older',v_more,'can_send',v_active);
end $$;
revoke all on function public.tenant_chat_history(uuid,bigint,bigint) from public,anon;
grant execute on function public.tenant_chat_history(uuid,bigint,bigint) to authenticated;

create or replace function public.tenant_chat_send(
  p_contract_id uuid,p_client_id uuid,p_body text
) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_body text:=btrim(p_body); v_existing tenant_chat_messages;
  v_name text; v_role text;
begin
  -- Serialize with contract termination and send retries. Allocate sequence after the lock.
  perform 1 from contracts where id=p_contract_id for update;
  if not tenant_chat_can_read(p_contract_id) then
    raise exception 'Bạn không còn quyền truy cập cuộc trò chuyện này.';
  end if;
  if v_body is null or char_length(v_body) not between 1 and 4000 or p_client_id is null then
    raise exception 'Nội dung tin nhắn cần từ 1 đến 4.000 ký tự.';
  end if;
  select * into v_existing from tenant_chat_messages
    where sender_id=auth.uid() and client_id=p_client_id;
  if found then
    if v_existing.contract_id<>p_contract_id or v_existing.body<>v_body then
      raise exception 'Nội dung lượt gửi đã thay đổi. Hãy tải lại rồi thử lại.';
    end if;
    return to_jsonb(v_existing);
  end if;
  if not exists(select 1 from contracts where id=p_contract_id and status='active') then
    raise exception 'Hợp đồng đã kết thúc. Cuộc trò chuyện chỉ còn xem lịch sử.';
  end if;
  if (select count(*) from tenant_chat_messages where sender_id=auth.uid()
      and created_at>clock_timestamp()-interval '1 minute')>=30 then
    raise exception 'Bạn đang gửi quá nhanh. Vui lòng đợi một phút rồi thử lại.';
  end if;
  if is_property_manager_or_owner(get_contract_property(p_contract_id)) then
    v_role:='management';
    select coalesce(nullif(full_name,''),'Chủ trọ / quản lý') into v_name
      from users where id=auth.uid();
  else
    v_role:='tenant';
    select t.full_name into v_name from tenant_login_grants g
      join tenants t on t.id=g.tenant_id
      join contract_tenants ct on ct.contract_id=g.contract_id and ct.tenant_id=g.tenant_id
      where g.user_id=auth.uid() and g.contract_id=p_contract_id and not g.revoked
        and t.deleted_at is null and ct.moved_out_at is null
        and (ct.moved_in_at is null or ct.moved_in_at<=current_date)
      order by g.created_at limit 1;
  end if;
  insert into tenant_chat_messages(contract_id,sender_id,sender_name,sender_role,client_id,body)
    values(p_contract_id,auth.uid(),coalesce(v_name,'Người dùng'),v_role,p_client_id,v_body)
    returning * into v_existing;
  return to_jsonb(v_existing);
end $$;
revoke all on function public.tenant_chat_send(uuid,uuid,text) from public,anon;
grant execute on function public.tenant_chat_send(uuid,uuid,text) to authenticated;

create or replace function public.tenant_chat_mark_read(p_contract_id uuid,p_last_seq bigint)
returns void language plpgsql security definer set search_path=public as $$
declare v_seq bigint;
begin
  if not tenant_chat_can_read(p_contract_id) then
    raise exception 'Bạn không còn quyền truy cập cuộc trò chuyện này.';
  end if;
  select coalesce(max(seq),0) into v_seq from tenant_chat_messages
    where contract_id=p_contract_id and seq<=p_last_seq;
  insert into tenant_chat_reads(contract_id,user_id,last_seq) values(p_contract_id,auth.uid(),v_seq)
    on conflict(contract_id,user_id) do update
      set last_seq=greatest(tenant_chat_reads.last_seq,excluded.last_seq);
end $$;
revoke all on function public.tenant_chat_mark_read(uuid,bigint) from public,anon;
grant execute on function public.tenant_chat_mark_read(uuid,bigint) to authenticated;
notify pgrst,'reload schema';
commit;
