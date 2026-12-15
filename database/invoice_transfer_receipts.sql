begin;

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
commit;
