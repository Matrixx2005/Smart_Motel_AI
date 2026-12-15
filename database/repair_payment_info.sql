-- Khoi phuc rieng phan thong tin chuyen khoan va ma QR.
-- Chay trong SQL Editor cua du an dang dung. Giu nguyen du lieu da luu.
begin;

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

notify pgrst, 'reload schema';
commit;
select 'PAYMENT_INFO_READY' as result;
