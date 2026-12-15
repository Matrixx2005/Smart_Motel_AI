-- Cổng người thuê v3: thông tin thanh toán + mã QR, thông tin phòng/bàn giao,
-- yêu cầu gia hạn hợp đồng và trao đổi trong từng yêu cầu.
-- Chạy SAU property_contract_fix.sql (và tenant_accounts.sql). Có thể chạy lại.
-- Không đổi bảng/hàm cũ; mọi dữ liệu mới nằm trong bảng riêng, chỉ truy cập qua RPC.
begin;

-- ---------------------------------------------------------------------------
-- 1. Thông tin chuyển khoản của nhà trọ (chủ trọ nhập, người thuê chỉ đọc)
-- ---------------------------------------------------------------------------
create table if not exists public.property_payment_info (
  property_id uuid primary key references public.properties(id) on delete cascade,
  bank_name text check (bank_name is null or char_length(bank_name) <= 100),
  account_number text check (account_number is null or char_length(account_number) <= 40),
  account_holder text check (account_holder is null or char_length(account_holder) <= 100),
  transfer_note text check (transfer_note is null or char_length(transfer_note) <= 200),
  -- Ảnh QR nhỏ lưu trực tiếp dạng data URL (giống chữ ký), không cần Storage.
  qr_image text check (qr_image is null or (
    qr_image ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$' and char_length(qr_image) <= 450000)),
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);
alter table public.property_payment_info enable row level security;
revoke all on public.property_payment_info from public, anon, authenticated;
grant all on public.property_payment_info to service_role;

create or replace function public.management_payment_info(p_property_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or not public.is_property_member(p_property_id) then
    raise exception 'Bạn không có quyền xem thông tin thanh toán của nhà trọ này.' using errcode='42501';
  end if;
  return coalesce((select jsonb_build_object('bank_name',bank_name,'account_number',account_number,
    'account_holder',account_holder,'transfer_note',transfer_note,'qr_image',qr_image)
    from public.property_payment_info where property_id=p_property_id),'{}'::jsonb);
end $$;
revoke all on function public.management_payment_info(uuid) from public, anon;
grant execute on function public.management_payment_info(uuid) to authenticated;

-- p_qr: null = giữ ảnh cũ; p_clear_qr = true xóa ảnh.
create or replace function public.management_save_payment_info(
  p_property_id uuid, p_bank text, p_number text, p_holder text, p_note text,
  p_qr text default null, p_clear_qr boolean default false
) returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or not public.is_property_manager_or_owner(p_property_id) then
    raise exception 'Chỉ chủ trọ hoặc quản lý được sửa thông tin thanh toán.' using errcode='42501';
  end if;
  if p_qr is not null and (p_qr !~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$' or char_length(p_qr) > 450000) then
    raise exception 'Ảnh QR không hợp lệ hoặc quá lớn (tối đa khoảng 300 KB, PNG/JPG/WebP).';
  end if;
  insert into public.property_payment_info(property_id,bank_name,account_number,account_holder,transfer_note,qr_image,updated_by)
  values(p_property_id,nullif(btrim(p_bank),''),nullif(btrim(p_number),''),nullif(btrim(p_holder),''),
    nullif(btrim(p_note),''),case when p_clear_qr then null else p_qr end,auth.uid())
  on conflict(property_id) do update set bank_name=excluded.bank_name,account_number=excluded.account_number,
    account_holder=excluded.account_holder,transfer_note=excluded.transfer_note,
    qr_image=case when p_clear_qr then null when p_qr is not null then p_qr else public.property_payment_info.qr_image end,
    updated_by=auth.uid(),updated_at=now();
end $$;
revoke all on function public.management_save_payment_info(uuid,text,text,text,text,text,boolean) from public, anon;
grant execute on function public.management_save_payment_info(uuid,text,text,text,text,text,boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Yêu cầu gia hạn hợp đồng
-- ---------------------------------------------------------------------------
create table if not exists public.contract_renewal_requests (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.contracts(id) on delete cascade,
  requested_by uuid not null references auth.users(id),
  months integer not null check (months between 1 and 60),
  note text check (note is null or char_length(note) <= 500),
  status text not null default 'pending' check (status in ('pending','approved','declined','cancelled')),
  response text check (response is null or char_length(response) <= 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id)
);
create unique index if not exists contract_renewal_one_pending
  on public.contract_renewal_requests(contract_id) where status='pending';
create index if not exists contract_renewal_contract_idx on public.contract_renewal_requests(contract_id,created_at desc);
alter table public.contract_renewal_requests enable row level security;
revoke all on public.contract_renewal_requests from public, anon, authenticated;
grant all on public.contract_renewal_requests to service_role;

create or replace function public.tenant_request_renewal(p_contract_id uuid,p_months integer,p_note text default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_end date; v_id uuid;
begin
  if not public.tenant_can_access(p_contract_id) then raise exception 'Bạn không có quyền truy cập phòng này.' using errcode='42501'; end if;
  select end_date into v_end from public.contracts where id=p_contract_id and status='active';
  if not found then raise exception 'Hợp đồng không còn hiệu lực.'; end if;
  if v_end is null then raise exception 'Hợp đồng không xác định thời hạn nên không cần gia hạn.'; end if;
  if p_months is null or p_months not between 1 and 60 then raise exception 'Số tháng gia hạn phải từ 1 đến 60.'; end if;
  if char_length(coalesce(p_note,''))>500 then raise exception 'Lời nhắn tối đa 500 ký tự.'; end if;
  begin
    insert into public.contract_renewal_requests(contract_id,requested_by,months,note)
    values(p_contract_id,auth.uid(),p_months,nullif(btrim(p_note),'')) returning id into v_id;
  exception when unique_violation then
    raise exception 'Bạn đã có một yêu cầu gia hạn đang chờ chủ trọ xử lý.';
  end;
  return v_id;
end $$;
revoke all on function public.tenant_request_renewal(uuid,integer,text) from public, anon;
grant execute on function public.tenant_request_renewal(uuid,integer,text) to authenticated;

create or replace function public.tenant_cancel_renewal(p_request_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_contract uuid;
begin
  select contract_id into v_contract from public.contract_renewal_requests where id=p_request_id and status='pending';
  if v_contract is null or not public.tenant_can_access(v_contract) then
    raise exception 'Không tìm thấy yêu cầu gia hạn đang chờ.'; end if;
  update public.contract_renewal_requests set status='cancelled',resolved_at=now(),resolved_by=auth.uid() where id=p_request_id;
end $$;
revoke all on function public.tenant_cancel_renewal(uuid) from public, anon;
grant execute on function public.tenant_cancel_renewal(uuid) to authenticated;

create or replace function public.management_renewal_requests(p_property_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null or not public.is_property_member(p_property_id) then
    raise exception 'Bạn không có quyền xem yêu cầu gia hạn.' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'contract_id',q.contract_id,'room_code',r.code,
      'months',q.months,'note',q.note,'created_at',q.created_at) order by q.created_at)
    from public.contract_renewal_requests q join public.contracts c on c.id=q.contract_id
    join public.rooms r on r.id=c.room_id
    where r.property_id=p_property_id and q.status='pending'),'[]'::jsonb);
end $$;
revoke all on function public.management_renewal_requests(uuid) from public, anon;
grant execute on function public.management_renewal_requests(uuid) to authenticated;

create or replace function public.management_resolve_renewal(p_request_id uuid,p_approve boolean,p_response text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_contract uuid;
begin
  select contract_id into v_contract from public.contract_renewal_requests where id=p_request_id and status='pending';
  if v_contract is null then raise exception 'Không tìm thấy yêu cầu gia hạn đang chờ.'; end if;
  if auth.uid() is null or not public.is_property_manager_or_owner(public.get_contract_property(v_contract)) then
    raise exception 'Chỉ chủ trọ hoặc quản lý được xử lý yêu cầu gia hạn.' using errcode='42501'; end if;
  if char_length(coalesce(p_response,''))>500 then raise exception 'Phản hồi tối đa 500 ký tự.'; end if;
  update public.contract_renewal_requests set status=case when p_approve then 'approved' else 'declined' end,
    response=nullif(btrim(p_response),''),resolved_at=now(),resolved_by=auth.uid() where id=p_request_id;
end $$;
revoke all on function public.management_resolve_renewal(uuid,boolean,text) from public, anon;
grant execute on function public.management_resolve_renewal(uuid,boolean,text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Trao đổi trong từng yêu cầu của người thuê
-- ---------------------------------------------------------------------------
create table if not exists public.tenant_request_messages (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.tenant_requests(id) on delete cascade,
  author_kind text not null check (author_kind in ('tenant','landlord')),
  author_id uuid not null references auth.users(id),
  author_name text not null check (char_length(author_name) between 1 and 120),
  body text not null check (char_length(btrim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists tenant_request_messages_idx on public.tenant_request_messages(request_id,created_at);
alter table public.tenant_request_messages enable row level security;
revoke all on public.tenant_request_messages from public, anon, authenticated;
grant all on public.tenant_request_messages to service_role;

create or replace function public.tenant_request_thread(p_request_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_contract uuid;
begin
  select contract_id into v_contract from public.tenant_requests where id=p_request_id;
  if v_contract is null or auth.uid() is null
    or not (public.tenant_can_access(v_contract) or public.is_property_member(public.get_contract_property(v_contract))) then
    raise exception 'Bạn không có quyền xem yêu cầu này.' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'author_kind',m.author_kind,
    'author_name',m.author_name,'body',m.body,'created_at',m.created_at) order by m.created_at,m.id)
    from public.tenant_request_messages m where m.request_id=p_request_id),'[]'::jsonb);
end $$;
revoke all on function public.tenant_request_thread(uuid) from public, anon;
grant execute on function public.tenant_request_thread(uuid) to authenticated;

create or replace function public.tenant_request_post_message(p_request_id uuid,p_body text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_contract uuid; v_status text; v_kind text; v_name text; v_id uuid;
begin
  select contract_id,status::text into v_contract,v_status from public.tenant_requests where id=p_request_id;
  if v_contract is null or auth.uid() is null then raise exception 'Không tìm thấy yêu cầu.'; end if;
  if char_length(btrim(coalesce(p_body,''))) not between 1 and 1000 then
    raise exception 'Tin nhắn phải từ 1 đến 1000 ký tự.'; end if;
  if public.is_property_manager_or_owner(public.get_contract_property(v_contract)) then
    v_kind:='landlord'; v_name:='Chủ trọ / Quản lý';
  elsif public.tenant_can_access(v_contract) then
    if v_status='resolved' then raise exception 'Yêu cầu đã xử lý xong. Hãy gửi yêu cầu mới nếu cần.'; end if;
    v_kind:='tenant';
    select t.full_name into v_name from public.tenant_login_grants g join public.tenants t on t.id=g.tenant_id
      where g.user_id=auth.uid() and g.contract_id=v_contract and not g.revoked order by g.created_at limit 1;
    v_name:=coalesce(v_name,'Người thuê');
  else
    raise exception 'Bạn không có quyền trả lời yêu cầu này.' using errcode='42501';
  end if;
  if (select count(*) from public.tenant_request_messages where request_id=p_request_id)>=100 then
    raise exception 'Cuộc trao đổi đã đạt giới hạn 100 tin nhắn. Hãy gửi yêu cầu mới.'; end if;
  insert into public.tenant_request_messages(request_id,author_kind,author_id,author_name,body)
  values(p_request_id,v_kind,auth.uid(),v_name,btrim(p_body)) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.tenant_request_post_message(uuid,text) from public, anon;
grant execute on function public.tenant_request_post_message(uuid,text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Dữ liệu bổ sung cho cổng người thuê (chỉ đọc)
-- ---------------------------------------------------------------------------
create or replace function public.tenant_portal_extras(p_contract_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_show boolean; v_property uuid; v_room uuid; v_tenant_sig text; v_landlord_sig text;
begin
  if not public.tenant_can_access(p_contract_id) then
    raise exception 'Bạn không có quyền truy cập phòng này.' using errcode='42501'; end if;
  select p.tenant_portal_show_billing,p.id,r.id,c.tenant_signature,c.landlord_signature
    into v_show,v_property,v_room,v_tenant_sig,v_landlord_sig
  from public.contracts c join public.rooms r on r.id=c.room_id join public.properties p on p.id=r.property_id
  where c.id=p_contract_id;
  return jsonb_build_object(
    'payment',case when v_show then coalesce((select jsonb_build_object('bank_name',bank_name,'account_number',account_number,
        'account_holder',account_holder,'transfer_note',transfer_note,'qr_image',qr_image)
        from public.property_payment_info where property_id=v_property),'{}'::jsonb) else null end,
    'occupants',coalesce((select jsonb_agg(jsonb_build_object('full_name',t.full_name,'is_representative',ct.is_representative)
        order by ct.is_representative desc,t.full_name)
      from public.contract_tenants ct join public.tenants t on t.id=ct.tenant_id
      where ct.contract_id=p_contract_id and ct.moved_out_at is null and t.deleted_at is null),'[]'::jsonb),
    'assets',coalesce((select jsonb_agg(jsonb_build_object('name',a.name,'quantity',a.quantity,
        'condition',a.condition,'notes',a.notes) order by a.name)
      from public.room_assets a where a.room_id=v_room),'[]'::jsonb),
    'handover',coalesce((select jsonb_agg(jsonb_build_object('id',h.id,'type',h.handover_type,'date',h.handover_date,
        'notes',h.notes,'compensation_amount',case when v_show then h.compensation_amount else null end,
        'items',coalesce((select jsonb_agg(jsonb_build_object('asset_name',i.asset_name,'condition',i.condition,'note',i.note)
          order by i.asset_name) from public.handover_report_items i where i.handover_report_id=h.id),'[]'::jsonb))
        order by h.handover_date desc,h.created_at desc)
      from (select * from public.handover_reports where contract_id=p_contract_id
            order by handover_date desc,created_at desc limit 5) h),'[]'::jsonb),
    'contract_template',(select content from public.contract_templates where property_id=v_property),
    'tenant_signature',v_tenant_sig,
    'landlord_signature',v_landlord_sig,
    'renewal',(select jsonb_build_object('id',q.id,'months',q.months,'note',q.note,'status',q.status,
        'response',q.response,'created_at',q.created_at)
      from public.contract_renewal_requests q where q.contract_id=p_contract_id
      order by (q.status='pending') desc,q.created_at desc limit 1)
  );
end $$;
revoke all on function public.tenant_portal_extras(uuid) from public, anon;
grant execute on function public.tenant_portal_extras(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
