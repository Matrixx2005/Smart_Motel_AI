-- Apply after tenant_portal_v3.sql and tenant_chat.sql. Safe to rerun.
begin;
alter table public.tenant_request_messages add column if not exists client_id uuid;
create unique index if not exists tenant_request_message_attempt
  on public.tenant_request_messages(author_id,client_id) where client_id is not null;

create or replace function public.tenant_request_post_message_once(
  p_request_id uuid,p_body text,p_client_id uuid
) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_contract uuid; v_status text; v_kind text; v_name text;
  v_existing public.tenant_request_messages; v_id uuid; v_body text:=btrim(p_body);
begin
  select contract_id,status::text into v_contract,v_status
    from public.tenant_requests where id=p_request_id for update;
  if v_contract is null or auth.uid() is null then raise exception 'Không tìm thấy yêu cầu.'; end if;
  if public.is_property_manager_or_owner(public.get_contract_property(v_contract)) then
    v_kind:='landlord'; v_name:='Chủ trọ / Quản lý';
  elsif public.tenant_can_access(v_contract) then
    v_kind:='tenant';
    select t.full_name into v_name from public.tenant_login_grants g
      join public.tenants t on t.id=g.tenant_id
      join public.contract_tenants ct on ct.contract_id=g.contract_id and ct.tenant_id=g.tenant_id
      where g.user_id=auth.uid() and g.contract_id=v_contract and not g.revoked
        and ct.moved_out_at is null and t.deleted_at is null
        and (ct.moved_in_at is null or ct.moved_in_at<=current_date)
      order by g.created_at limit 1;
    v_name:=coalesce(v_name,'Người thuê');
  else
    raise exception 'Bạn không có quyền trả lời yêu cầu này.' using errcode='42501';
  end if;
  if char_length(coalesce(v_body,'')) not between 1 and 1000 or p_client_id is null then
    raise exception 'Tin nhắn phải từ 1 đến 1000 ký tự.'; end if;
  select * into v_existing from public.tenant_request_messages
    where author_id=auth.uid() and client_id=p_client_id;
  if found then
    if v_existing.request_id<>p_request_id or v_existing.body<>v_body then
      raise exception 'Nội dung lượt gửi đã thay đổi. Hãy tải lại rồi thử lại.';
    end if;
    return v_existing.id;
  end if;
  if v_kind='tenant' and v_status='resolved' then
    raise exception 'Yêu cầu đã xử lý xong. Hãy gửi yêu cầu mới nếu cần.'; end if;
  if (select count(*) from public.tenant_request_messages where request_id=p_request_id)>=100 then
    raise exception 'Cuộc trao đổi đã đạt giới hạn 100 tin nhắn. Hãy gửi yêu cầu mới.'; end if;
  insert into public.tenant_request_messages(request_id,author_kind,author_id,author_name,body,client_id)
    values(p_request_id,v_kind,auth.uid(),v_name,v_body,p_client_id) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.tenant_request_post_message_once(uuid,text,uuid) from public,anon;
grant execute on function public.tenant_request_post_message_once(uuid,text,uuid) to authenticated;

-- Retain the original entry point for older app builds.
create or replace function public.tenant_request_post_message(p_request_id uuid,p_body text)
returns uuid language sql security definer set search_path=public,pg_temp as $$
  select public.tenant_request_post_message_once(p_request_id,p_body,gen_random_uuid())
$$;
revoke all on function public.tenant_request_post_message(uuid,text) from public,anon;
grant execute on function public.tenant_request_post_message(uuid,text) to authenticated;

create or replace function public.tenant_chat_unread(
  p_contract_id uuid default null,p_property_id uuid default null
) returns bigint language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or (p_contract_id is null and p_property_id is null)
    or (p_contract_id is not null and p_property_id is not null) then
    raise exception 'Thông tin cuộc trò chuyện chưa hợp lệ.'; end if;
  if p_property_id is not null then
    if not coalesce(public.is_property_manager_or_owner(p_property_id),false) then
      raise exception 'Bạn không có quyền xem tin nhắn của nhà trọ này.' using errcode='42501'; end if;
  elsif not public.tenant_chat_can_read(p_contract_id) then
    raise exception 'Bạn không còn quyền truy cập cuộc trò chuyện này.' using errcode='42501';
  end if;
  return (
    select count(*) from public.tenant_chat_messages m
    join public.contracts c on c.id=m.contract_id
    join public.rooms r on r.id=c.room_id
    join public.properties p on p.id=r.property_id
    left join public.tenant_chat_reads seen
      on seen.contract_id=m.contract_id and seen.user_id=auth.uid()
    where (p_contract_id is null or c.id=p_contract_id)
      and (p_property_id is null or r.property_id=p_property_id)
      and r.deleted_at is null and p.deleted_at is null
      and m.sender_id<>auth.uid() and m.seq>coalesce(seen.last_seq,0)
  );
end $$;
revoke all on function public.tenant_chat_unread(uuid,uuid) from public,anon;
grant execute on function public.tenant_chat_unread(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
