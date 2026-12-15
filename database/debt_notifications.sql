-- =========================================================
-- Thông báo nợ cho người thuê/chủ trọ qua WEBSITE (banner —
-- không cần migration, tính trực tiếp ở Flutter) + SMS thật (qua
-- eSMS.vn) + Push notification trình duyệt (Web Push/VAPID).
--
-- CHẠY SAU tất cả các file tenant_portal_*.sql. File này CHỈ tạo
-- bảng log/bảng subscription — việc GỬI SMS/PUSH THẬT nằm ở 2
-- Edge Function riêng (`supabase/functions/send-debt-sms`,
-- `supabase/functions/send-debt-push`), BẠN PHẢI TỰ DEPLOY bằng
-- Supabase CLI (xem README mục 34 — không deploy được chỉ bằng SQL
-- Editor như các migration khác).
-- =========================================================

-- ---------------------------------------------------------
-- 1. Log các lần gửi SMS nhắc nợ — để chủ trọ biết đã gửi cho
--    phòng nào, lúc nào, thành công/thất bại, và TRÁNH gửi trùng
--    quá nhiều lần trong thời gian ngắn (Edge Function tự kiểm tra
--    log này trước khi gửi lại).
-- ---------------------------------------------------------

create table if not exists sms_notifications (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references contracts(id) on delete cascade,
  phone text not null,
  message text not null,
  total_debt integer not null,
  status text not null check (status in ('sent', 'failed')),
  error_message text,
  sent_at timestamptz not null default now()
);

create index if not exists sms_notifications_contract_id_idx
  on sms_notifications (contract_id);

comment on table sms_notifications is
  'Log các lần gửi SMS nhắc nợ qua eSMS.vn — do Edge Function '
  'send-debt-sms ghi bằng service role (KHÔNG cấp insert cho '
  'client), chỉ để chủ trọ/quản lý XEM lại lịch sử đã gửi.';

alter table sms_notifications enable row level security;

drop policy if exists sms_notifications_select on sms_notifications;
create policy sms_notifications_select on sms_notifications
  for select using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = sms_notifications.contract_id
        and is_property_member(r.property_id)
    )
  );

-- KHÔNG grant insert/update/delete cho authenticated/anon — chỉ
-- Edge Function (dùng service role key, tự bỏ qua RLS) mới ghi được.
grant select on sms_notifications to authenticated;

-- ---------------------------------------------------------
-- 2. Đăng ký nhận Push notification trình duyệt (Web Push, chuẩn
--    VAPID) — MỖI DÒNG là một "đăng ký" của một trình duyệt/thiết bị
--    cụ thể, gắn với MỘT TRONG HAI: property_id (chủ trọ/quản lý,
--    nhận thông báo tổng hợp cho cả nhà trọ) hoặc contract_id
--    (người thuê, nhận thông báo riêng cho hợp đồng của mình, đăng
--    ký ngay tại trang /tra-cuu — không cần đăng nhập).
-- ---------------------------------------------------------

create table if not exists push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  property_id uuid references properties(id) on delete cascade,
  contract_id uuid references contracts(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth_key text not null,
  created_at timestamptz not null default now(),
  constraint push_subscriptions_exactly_one_owner check (
    (property_id is not null and contract_id is null)
    or (property_id is null and contract_id is not null)
  )
);

create index if not exists push_subscriptions_property_id_idx
  on push_subscriptions (property_id);
create index if not exists push_subscriptions_contract_id_idx
  on push_subscriptions (contract_id);

comment on table push_subscriptions is
  'Đăng ký Web Push (VAPID) của từng trình duyệt — chủ trọ/quản lý '
  'đăng ký qua RLS thường (property_id); người thuê đăng ký qua RPC '
  'security-definer tenant_portal_subscribe_push (contract_id), '
  'giống cách tenant_requests được tạo qua tenant_portal_submit_request.';

alter table push_subscriptions enable row level security;

-- Chủ trọ/quản lý: tự quản lý đăng ký của NHÀ TRỌ mình (property_id).
drop policy if exists push_subscriptions_property_select on push_subscriptions;
create policy push_subscriptions_property_select on push_subscriptions
  for select using (property_id is not null and is_property_member(property_id));

drop policy if exists push_subscriptions_property_insert on push_subscriptions;
create policy push_subscriptions_property_insert on push_subscriptions
  for insert with check (property_id is not null and is_property_manager_or_owner(property_id));

drop policy if exists push_subscriptions_property_delete on push_subscriptions;
create policy push_subscriptions_property_delete on push_subscriptions
  for delete using (property_id is not null and is_property_manager_or_owner(property_id));

-- Người thuê: KHÔNG cấp insert trực tiếp (không đăng nhập, không có
-- auth.uid()) — chỉ tạo được qua RPC bên dưới. Cũng không cấp select
-- cho client nào (người thuê không cần xem lại danh sách đăng ký của
-- chính mình, Edge Function đọc bằng service role).
grant select, insert, delete on push_subscriptions to authenticated;

-- RPC cho người thuê tự đăng ký nhận push cho hợp đồng của mình —
-- xác thực lại mã phòng + số điện thoại giống tenant_portal_lookup,
-- KHÔNG insert thẳng (bảng không cấp insert cho anon).
create or replace function tenant_portal_subscribe_push(
  p_room_code text,
  p_phone text,
  p_endpoint text,
  p_p256dh text,
  p_auth_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_contract_id uuid;
begin
  select c.id into v_contract_id
  from contracts c
  join rooms r on r.id = c.room_id
  join contract_tenants ct on ct.contract_id = c.id
  join tenants t on t.id = ct.tenant_id
  where upper(trim(r.code)) = upper(trim(p_room_code))
    and trim(t.phone) = trim(p_phone)
    and t.phone is not null
  order by (case when c.status = 'active' then 0 else 1 end), c.created_at desc
  limit 1;

  if v_contract_id is null then
    return jsonb_build_object('ok', false, 'message', 'Không tìm thấy hợp đồng khớp mã phòng và số điện thoại.');
  end if;

  insert into push_subscriptions (contract_id, endpoint, p256dh, auth_key)
  values (v_contract_id, p_endpoint, p_p256dh, p_auth_key)
  on conflict (endpoint) do update set
    contract_id = excluded.contract_id,
    p256dh = excluded.p256dh,
    auth_key = excluded.auth_key;

  return jsonb_build_object('ok', true, 'message', 'Đã bật thông báo trình duyệt cho hợp đồng này.');
end;
$$;

revoke all on function tenant_portal_subscribe_push(text, text, text, text, text) from public;
grant execute on function tenant_portal_subscribe_push(text, text, text, text, text) to anon, authenticated;
