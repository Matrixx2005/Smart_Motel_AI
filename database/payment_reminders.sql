-- Nhắc nộp tiền phòng gửi thẳng vào tài khoản người thuê.
-- Chạy sau tenant_accounts.sql (cần tenant_can_access) và billing_setup.sql.
-- An toàn khi chạy lại; không đụng dữ liệu hóa đơn/thanh toán.
begin;
do $$ begin
  if to_regclass('public.invoices') is null
     or to_regprocedure('public.tenant_can_access(uuid)') is null
     or to_regprocedure('public.is_property_manager_or_owner(uuid)') is null then
    raise exception 'MISSING_PREREQUISITE: cài billing_setup.sql và tenant_accounts.sql trước.';
  end if;
end $$;

create table if not exists public.payment_reminders (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices(id) on delete cascade,
  contract_id uuid not null references public.contracts(id) on delete cascade,
  sent_by uuid references auth.users(id) on delete set null,
  message text check (message is null or char_length(message) <= 500),
  created_at timestamptz not null default now(),
  -- Lần đầu người thuê mở nhắc nhở này trong ứng dụng.
  seen_at timestamptz
);
create index if not exists payment_reminders_contract_idx
  on public.payment_reminders(contract_id, created_at desc);
create index if not exists payment_reminders_invoice_idx
  on public.payment_reminders(invoice_id, created_at desc);
alter table public.payment_reminders enable row level security;
revoke all on public.payment_reminders from public, anon, authenticated;
grant all on public.payment_reminders to service_role;

-- Chủ trọ/quản lý gửi nhắc cho một hóa đơn còn nợ.
create or replace function public.send_payment_reminder(p_invoice_id uuid, p_message text default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v record;
  v_message text := nullif(trim(coalesce(p_message, '')), '');
  v_id uuid;
  v_at timestamptz;
begin
  select i.id, i.contract_id, i.status, i.total, i.paid_amount, r.property_id,
         coalesce(p.tenant_portal_show_billing, true) as show_billing
    into v
    from public.invoices i
    join public.rooms r on r.id = i.room_id
    join public.properties p on p.id = r.property_id
   where i.id = p_invoice_id and r.deleted_at is null and p.deleted_at is null;
  if not found or auth.uid() is null
     or not coalesce(public.is_property_manager_or_owner(v.property_id), false) then
    raise exception 'Bạn không có quyền gửi nhắc cho hóa đơn này.' using errcode = '42501';
  end if;
  if v.status in ('draft', 'void', 'paid') or v.total <= v.paid_amount then
    raise exception 'Hóa đơn này không còn khoản cần thu.' using errcode = '22023';
  end if;
  if not v.show_billing then
    raise exception 'Cổng người thuê đang ẩn hóa đơn. Bật hiển thị hóa đơn trước khi gửi nhắc.' using errcode = '22023';
  end if;
  if v_message is not null and char_length(v_message) > 500 then
    raise exception 'Lời nhắn tối đa 500 ký tự.' using errcode = '22023';
  end if;
  if exists (select 1 from public.payment_reminders x
              where x.invoice_id = p_invoice_id and x.created_at > now() - interval '10 minutes') then
    raise exception 'Vừa gửi nhắc cho hóa đơn này. Vui lòng đợi ít phút rồi gửi lại.' using errcode = '22023';
  end if;
  insert into public.payment_reminders(invoice_id, contract_id, sent_by, message)
    values (p_invoice_id, v.contract_id, auth.uid(), v_message)
    returning id, created_at into v_id, v_at;
  return jsonb_build_object('id', v_id, 'created_at', v_at);
end $$;

-- Lần nhắc gần nhất của mỗi hóa đơn còn nợ trong nhà trọ (cho trang chủ trọ).
create or replace function public.payment_reminder_status(p_property_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not coalesce(public.is_property_member(p_property_id), false) then
    raise exception 'Bạn không có quyền xem nhắc nộp tiền.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'invoice_id', s.invoice_id, 'count', s.count,
      'last_sent_at', s.last_sent_at, 'seen_at', s.seen_at) order by s.last_sent_at desc)
    from (
      select x.invoice_id, count(*) as count, max(x.created_at) as last_sent_at,
             (array_agg(x.seen_at order by x.created_at desc))[1] as seen_at
        from public.payment_reminders x
        join public.invoices i on i.id = x.invoice_id
        join public.rooms r on r.id = i.room_id
       where r.property_id = p_property_id
         and i.status not in ('draft', 'void', 'paid') and i.total > i.paid_amount
       group by x.invoice_id
    ) s), '[]'::jsonb);
end $$;

-- Nhắc nhở còn hiệu lực của người thuê: mỗi hóa đơn còn nợ một mục (lần nhắc mới nhất).
create or replace function public.tenant_payment_reminders(p_contract_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not coalesce(public.tenant_can_access(p_contract_id), false) then
    raise exception 'Bạn không có quyền xem nhắc nộp tiền.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(t) order by t.created_at desc)
    from (
      select distinct on (x.invoice_id)
             x.id, x.invoice_id, x.message, x.created_at, x.seen_at,
             i.period_month, i.due_date, i.total, i.paid_amount,
             (i.total - i.paid_amount) as remaining
        from public.payment_reminders x
        join public.invoices i on i.id = x.invoice_id
        join public.rooms r on r.id = i.room_id
        join public.properties p on p.id = r.property_id
       where x.contract_id = p_contract_id and i.contract_id = p_contract_id
         and coalesce(p.tenant_portal_show_billing, true)
         and i.status not in ('draft', 'void', 'paid') and i.total > i.paid_amount
       order by x.invoice_id, x.created_at desc
    ) t), '[]'::jsonb);
end $$;

-- Người thuê đánh dấu đã xem để chủ trọ biết nhắc nhở đã tới nơi.
create or replace function public.tenant_payment_reminders_seen(p_contract_id uuid, p_ids uuid[])
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not coalesce(public.tenant_can_access(p_contract_id), false) then
    raise exception 'Bạn không có quyền với nhắc nộp tiền này.' using errcode = '42501';
  end if;
  update public.payment_reminders set seen_at = now()
   where contract_id = p_contract_id and id = any(coalesce(p_ids, '{}')) and seen_at is null;
end $$;

revoke all on function public.send_payment_reminder(uuid, text) from public, anon;
revoke all on function public.payment_reminder_status(uuid) from public, anon;
revoke all on function public.tenant_payment_reminders(uuid) from public, anon;
revoke all on function public.tenant_payment_reminders_seen(uuid, uuid[]) from public, anon;
grant execute on function public.send_payment_reminder(uuid, text) to authenticated;
grant execute on function public.payment_reminder_status(uuid) to authenticated;
grant execute on function public.tenant_payment_reminders(uuid) to authenticated;
grant execute on function public.tenant_payment_reminders_seen(uuid, uuid[]) to authenticated;
notify pgrst, 'reload schema';
commit;
