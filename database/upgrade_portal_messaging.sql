-- Upgrade portal support threads, transfer receipts and chat reliability.
-- Existing base through property_contract_fix.sql is required.
-- All changes are atomic. Safe to rerun. Does not recreate tenant accounts.
begin;
do $$
declare dependency text;
begin
  foreach dependency in array array[
    'properties','rooms','contracts','contract_tenants','tenants','tenant_requests',
    'tenant_login_grants','invoices','payments','room_assets','handover_reports',
    'handover_report_items','contract_templates'
  ] loop
    if to_regclass('public.' || dependency) is null then
      raise exception 'MISSING_PREREQUISITE: public.%. Apply the base migrations first.', dependency;
    end if;
  end loop;
  foreach dependency in array array[
    'tenant_can_access(uuid)','get_contract_property(uuid)',
    'is_property_member(uuid)','is_property_manager_or_owner(uuid)',
    'record_payment_once(uuid,uuid,uuid,payment_kind,bigint,payment_method,timestamp with time zone,text)'
  ] loop
    if to_regprocedure('public.' || dependency) is null then
      raise exception 'MISSING_PREREQUISITE: public.%. Apply the base migrations first.', dependency;
    end if;
  end loop;
end $$;

-- Source: tenant_portal_v3.sql
-- Cổng người thuê v3: thông tin thanh toán + mã QR, thông tin phòng/bàn giao,
-- yêu cầu gia hạn hợp đồng và trao đổi trong từng yêu cầu.
-- Chạy SAU property_contract_fix.sql (và tenant_accounts.sql). Có thể chạy lại.
-- Không đổi bảng/hàm cũ; mọi dữ liệu mới nằm trong bảng riêng, chỉ truy cập qua RPC.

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


-- Source: invoice_transfer_receipts.sql

create table if not exists public.invoice_transfer_receipts (
  id uuid primary key,
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  sender_id uuid not null,
  amount bigint not null check (amount > 0),
  image_bytes bytea not null check (octet_length(image_bytes) between 1 and 2097152),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reason text,
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid,
  payment_id uuid references public.payments(id) on delete set null
);
alter table public.invoice_transfer_receipts enable row level security;
revoke all on public.invoice_transfer_receipts from public, anon, authenticated;
create index if not exists invoice_transfer_receipts_invoice_idx
  on public.invoice_transfer_receipts(invoice_id, submitted_at desc);
create unique index if not exists invoice_transfer_receipts_pending_idx
  on public.invoice_transfer_receipts(invoice_id, sender_id) where status = 'pending';

create or replace function public.invoice_receipt_access(p_invoice uuid, p_manage boolean)
returns public.invoices language plpgsql security definer set search_path=public,pg_temp as $$
declare
  bill public.invoices;
  house public.properties;
begin
  select * into bill from public.invoices where id = p_invoice;
  select * into house from public.properties where id = public.get_contract_property(bill.contract_id)
    and deleted_at is null;
  if auth.uid() is null or house.id is null
    or (p_manage is true and not coalesce(public.is_property_manager_or_owner(house.id), false))
    or (p_manage is not true and (
      not coalesce(house.tenant_portal_show_billing, false)
      or bill.status in ('draft','void')
      or not public.tenant_can_access(bill.contract_id))) then
    raise exception 'Bạn không có quyền xem biên lai hóa đơn này.' using errcode='42501';
  end if;
  return bill;
end $$;
revoke all on function public.invoice_receipt_access(uuid,boolean) from public,anon,authenticated;

create or replace function public.invoice_receipts(p_invoice uuid,p_manage boolean,p_receipt uuid default null)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
begin
  perform public.invoice_receipt_access(p_invoice,p_manage);
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id',r.id,'amount',r.amount,'status',
      case when r.status = 'approved' and r.payment_id is null then 'reversed' else r.status end,
      'reason',r.reason,'submitted_at',r.submitted_at,
      'image',case when p_receipt is not null then encode(r.image_bytes,'base64') end
    ) order by r.submitted_at desc,r.id),'[]'::jsonb)
    from (
      select * from public.invoice_transfer_receipts
      where invoice_id=p_invoice and (p_manage is true or sender_id=auth.uid())
        and (p_receipt is null or id=p_receipt)
      order by (status = 'pending') desc,submitted_at desc,id limit 50
    ) r
  );
end $$;

create or replace function public.submit_invoice_receipt(p_invoice uuid,p_receipt uuid,p_amount bigint,p_image text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare
  bill public.invoices;
  photo bytea;
  previous public.invoice_transfer_receipts;
begin
  bill := public.invoice_receipt_access(p_invoice,false);
  perform 1 from public.contracts where id=bill.contract_id for update;
  bill := public.invoice_receipt_access(p_invoice,false);
  if p_receipt is null or p_image is null or length(p_image)>2796204 then
    raise exception 'Ảnh biên lai phải nhỏ hơn hoặc bằng 2 MB.';
  end if;
  photo := decode(p_image,'base64');
  if octet_length(photo)>2097152 or not (
    substring(photo from 1 for 8)=decode('89504e470d0a1a0a','hex')
    or substring(photo from 1 for 3)=decode('ffd8ff','hex')
    or (substring(photo from 1 for 4)=convert_to('RIFF','UTF8')
      and substring(photo from 9 for 4)=convert_to('WEBP','UTF8'))) then
    raise exception 'Ảnh biên lai phải là JPG, PNG hoặc WebP và tối đa 2 MB.';
  end if;
  select * into previous from public.invoice_transfer_receipts where id=p_receipt;
  if found then
    if previous.invoice_id=p_invoice and previous.sender_id=auth.uid()
      and previous.amount=p_amount and previous.image_bytes=photo then return; end if;
    raise exception 'Mã biên lai đã được sử dụng.';
  end if;
  if p_amount is null or p_amount<=0 or p_amount>bill.total-bill.paid_amount then
    raise exception 'Số tiền phải lớn hơn 0 và không vượt số còn nợ.';
  end if;
  if exists (select 1 from public.invoice_transfer_receipts where invoice_id=p_invoice
      and sender_id=auth.uid() and status='pending') then
    raise exception 'Bạn đã có biên lai đang chờ đối soát cho hóa đơn này.';
  end if;
  if (select count(*) from public.invoice_transfer_receipts where invoice_id=p_invoice
      and sender_id=auth.uid() and submitted_at>now()-interval '1 hour') >= 5 then
    raise exception 'Bạn đã gửi nhiều biên lai. Hãy thử lại sau.';
  end if;
  insert into public.invoice_transfer_receipts(id,invoice_id,sender_id,amount,image_bytes)
    values(p_receipt,p_invoice,auth.uid(),p_amount,photo);
end $$;

create or replace function public.review_invoice_receipt(
  p_invoice uuid,p_receipt uuid,p_approve boolean,p_reason text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare
  bill public.invoices;
  receipt public.invoice_transfer_receipts;
  payment uuid;
  reason_text text := nullif(trim(p_reason),'');
begin
  bill := public.invoice_receipt_access(p_invoice,true);
  perform 1 from public.contracts where id=bill.contract_id for update;
  bill := public.invoice_receipt_access(p_invoice,true);
  select * into receipt from public.invoice_transfer_receipts
    where id=p_receipt and invoice_id=p_invoice for update;
  if not found then raise exception 'Không tìm thấy biên lai.'; end if;
  if (p_approve is true and receipt.status='approved')
    or (p_approve is false and receipt.status='rejected') then return; end if;
  if receipt.status<>'pending' or p_approve is null then
    raise exception 'Biên lai đã được xử lý hoặc thao tác không hợp lệ.';
  end if;
  if p_approve then
    payment := public.record_payment_once(receipt.id,bill.contract_id,bill.id,
      'invoice',receipt.amount,'bank_transfer',now(),'Đối soát biên lai chuyển khoản');
  elsif reason_text is null or char_length(reason_text)>300 then
    raise exception 'Nhập lý do từ chối từ 1 đến 300 ký tự.';
  end if;
  update public.invoice_transfer_receipts set
    status=case when p_approve then 'approved' else 'rejected' end,
    reason=case when p_approve then null else reason_text end,
    reviewed_at=now(),reviewed_by=auth.uid(),payment_id=payment
    where id=receipt.id;
end $$;
revoke all on function public.invoice_receipts(uuid,boolean,uuid),
  public.submit_invoice_receipt(uuid,uuid,bigint,text),
  public.review_invoice_receipt(uuid,uuid,boolean,text) from public,anon;
grant execute on function public.invoice_receipts(uuid,boolean,uuid),
  public.submit_invoice_receipt(uuid,uuid,bigint,text),
  public.review_invoice_receipt(uuid,uuid,boolean,text) to authenticated;
notify pgrst,'reload schema';


-- Source: tenant_chat.sql
-- Run after tenant_accounts.sql. Chat is shared by occupants of the same contract.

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


-- Source: messaging_reliability.sql
-- Apply after tenant_portal_v3.sql and tenant_chat.sql. Safe to rerun.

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
