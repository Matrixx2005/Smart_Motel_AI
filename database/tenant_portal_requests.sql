-- =========================================================
-- Trải nghiệm người thuê (phần 2): chủ trọ KIỂM SOÁT được cổng tra
-- cứu công khai (/tra-cuu) có hiện thông tin tài chính (hóa đơn, tiền
-- điện nước, trạng thái thanh toán, tiền cọc) hay không, và người
-- thuê gửi được yêu cầu/phản hồi (sửa chữa, khiếu nại...) ngay từ
-- cổng tra cứu mà không cần tài khoản.
-- =========================================================

-- ---------------------------------------------------------
-- 1. Cài đặt cổng người thuê — 2 cờ trên `properties`, mặc định BẬT
--    (giữ hành vi hiện tại) để không phá dữ liệu/trải nghiệm cũ.
-- ---------------------------------------------------------

alter table properties
  add column if not exists tenant_portal_show_billing boolean not null default true,
  add column if not exists tenant_portal_allow_requests boolean not null default true;

comment on column properties.tenant_portal_show_billing is
  'Cổng /tra-cuu có hiện hóa đơn, tiền điện nước, trạng thái thanh toán, '
  'tiền thuê/tiền cọc cho người thuê xem không. false = người thuê chỉ '
  'thấy thông tin hợp đồng cơ bản (phòng, thời hạn, danh sách người ở).';

comment on column properties.tenant_portal_allow_requests is
  'Cổng /tra-cuu có cho người thuê gửi yêu cầu/phản hồi (sửa chữa, '
  'khiếu nại...) không — xem bảng tenant_requests.';

-- ---------------------------------------------------------
-- 2. Yêu cầu/phản hồi từ người thuê — gửi qua cổng tra cứu (không cần
--    tài khoản), chủ trọ/quản lý xem và xử lý trong app.
-- ---------------------------------------------------------

create type tenant_request_category as enum ('repair', 'complaint', 'other');
create type tenant_request_status as enum ('new', 'in_progress', 'resolved');

create table tenant_requests (
  id uuid primary key default gen_random_uuid(),
  -- Không có property_id trực tiếp (giống payments) — xác định nhà
  -- trọ qua contract_id -> rooms.room_id -> property_id khi cần lọc/RLS.
  contract_id uuid not null references contracts(id) on delete cascade,
  category tenant_request_category not null default 'other',
  description text not null check (char_length(trim(description)) > 0),
  status tenant_request_status not null default 'new',
  -- Ghi chú xử lý của chủ trọ/quản lý — hiển thị lại cho người thuê ở
  -- lần tra cứu sau (xem tenant_portal_lookup bên dưới).
  landlord_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index tenant_requests_contract_idx on tenant_requests (contract_id, created_at desc);

create trigger trg_tenant_requests_updated_at
  before update on tenant_requests
  for each row execute function set_updated_at();

alter table tenant_requests enable row level security;

create policy tenant_requests_select on tenant_requests
  for select using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = tenant_requests.contract_id
        and is_property_member(r.property_id)
    )
  );

-- Giống maintenance_tasks: chỉ owner/manager cập nhật trạng thái/ghi
-- chú xử lý được, nhân viên chỉ xem để biết có yêu cầu mới.
create policy tenant_requests_update on tenant_requests
  for update using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = tenant_requests.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

create policy tenant_requests_delete on tenant_requests
  for delete using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = tenant_requests.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

-- KHÔNG cấp insert cho authenticated/anon ở đây — dòng mới CHỈ được
-- tạo qua hàm `tenant_portal_submit_request` bên dưới (security
-- definer, tự kiểm tra mã phòng + SĐT khớp VÀ nhà trọ có cho phép gửi
-- yêu cầu hay không trước khi insert), không cho client insert thẳng.
grant select, update, delete on tenant_requests to authenticated;

-- ---------------------------------------------------------
-- 3. Cập nhật tenant_portal_lookup — đọc thêm 2 cờ cài đặt của nhà
--    trọ, ẨN hẳn phần tài chính khi tenant_portal_show_billing = false
--    (không chỉ ẩn ở UI — để không gửi dữ liệu nhạy cảm ra ngoài khi
--    chủ trọ đã tắt), và trả kèm 3 yêu cầu gần nhất của hợp đồng để
--    người thuê biết yêu cầu đã gửi đang ở trạng thái nào.
-- ---------------------------------------------------------

create or replace function tenant_portal_lookup(p_room_code text, p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_contract_id uuid;
  v_show_billing boolean;
  v_allow_requests boolean;
  v_result jsonb;
begin
  select c.id, p.tenant_portal_show_billing, p.tenant_portal_allow_requests
    into v_contract_id, v_show_billing, v_allow_requests
  from contracts c
  join rooms r on r.id = c.room_id
  join properties p on p.id = r.property_id
  join contract_tenants ct on ct.contract_id = c.id
  join tenants t on t.id = ct.tenant_id
  where upper(trim(r.code)) = upper(trim(p_room_code))
    and trim(t.phone) = trim(p_phone)
    and t.phone is not null
  order by (case when c.status = 'active' then 0 else 1 end), c.created_at desc
  limit 1;

  if v_contract_id is null then
    return null;
  end if;

  select jsonb_build_object(
    'settings', jsonb_build_object(
      'show_billing', v_show_billing,
      'allow_requests', v_allow_requests
    ),
    'contract', jsonb_build_object(
      'id', c.id,
      'room_code', r.code,
      'start_date', c.start_date,
      'end_date', c.end_date,
      -- Ẩn tiền thuê/cọc khi chủ trọ tắt hiện tài chính — trả null,
      -- KHÔNG phải trả số liệu rồi để Flutter tự ẩn (ẩn ở client vẫn
      -- là dữ liệu đã lọt ra ngoài response).
      'monthly_rent', case when v_show_billing then c.monthly_rent else null end,
      'deposit_amount', case when v_show_billing then c.deposit_amount else null end,
      'deposit_status', case when v_show_billing then c.deposit_status else null end,
      'status', c.status
    ),
    'tenants', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'full_name', t2.full_name,
        'is_representative', ct2.is_representative
      )), '[]'::jsonb)
      from contract_tenants ct2
      join tenants t2 on t2.id = ct2.tenant_id
      where ct2.contract_id = c.id
    ),
    'invoices', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id,
        'period_month', i.period_month,
        'issue_date', i.issue_date,
        'due_date', i.due_date,
        'subtotal', i.subtotal,
        'previous_balance', i.previous_balance,
        'total', i.total,
        'paid_amount', i.paid_amount,
        'status', i.status,
        'items', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'item_type', ii.item_type,
            'description', ii.description,
            'quantity', ii.quantity,
            'unit_price', ii.unit_price,
            'amount', ii.amount
          )), '[]'::jsonb)
          from invoice_items ii
          where ii.invoice_id = i.id
        )
      ) order by i.period_month desc), '[]'::jsonb)
      from invoices i
      where i.contract_id = c.id
    ) end,
    'requests', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'category', tr.category,
        'description', tr.description,
        'status', tr.status,
        'landlord_note', tr.landlord_note,
        'created_at', tr.created_at
      ) order by tr.created_at desc), '[]'::jsonb)
      from (
        select * from tenant_requests
        where tenant_requests.contract_id = c.id
        order by created_at desc
        limit 3
      ) tr
    )
  ) into v_result
  from contracts c
  join rooms r on r.id = c.room_id
  where c.id = v_contract_id;

  return v_result;
end;
$$;

revoke all on function tenant_portal_lookup(text, text) from public;
grant execute on function tenant_portal_lookup(text, text) to anon, authenticated;

-- ---------------------------------------------------------
-- 4. Người thuê gửi yêu cầu/phản hồi — xác thực lại mã phòng + SĐT
--    (giống tenant_portal_lookup) để chỉ ghi vào ĐÚNG hợp đồng của
--    người gọi, và kiểm tra nhà trọ có cho phép gửi yêu cầu không.
--    Trả về jsonb {ok, message} để Flutter hiển thị thông báo rõ
--    ràng, không cần parse lỗi Postgres thô.
-- ---------------------------------------------------------

create or replace function tenant_portal_submit_request(
  p_room_code text,
  p_phone text,
  p_category text,
  p_description text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_contract_id uuid;
  v_allow_requests boolean;
  v_category tenant_request_category;
begin
  if trim(coalesce(p_description, '')) = '' then
    return jsonb_build_object('ok', false, 'message', 'Vui lòng nhập nội dung yêu cầu.');
  end if;

  select c.id, p.tenant_portal_allow_requests
    into v_contract_id, v_allow_requests
  from contracts c
  join rooms r on r.id = c.room_id
  join properties p on p.id = r.property_id
  join contract_tenants ct on ct.contract_id = c.id
  join tenants t on t.id = ct.tenant_id
  where upper(trim(r.code)) = upper(trim(p_room_code))
    and trim(t.phone) = trim(p_phone)
    and t.phone is not null
  order by (case when c.status = 'active' then 0 else 1 end), c.created_at desc
  limit 1;

  if v_contract_id is null then
    return jsonb_build_object(
      'ok', false,
      'message', 'Không tìm thấy hợp đồng khớp mã phòng và số điện thoại.'
    );
  end if;

  if not coalesce(v_allow_requests, true) then
    return jsonb_build_object(
      'ok', false,
      'message', 'Nhà trọ hiện không nhận yêu cầu qua cổng tra cứu. '
        'Vui lòng liên hệ trực tiếp chủ nhà trọ.'
    );
  end if;

  begin
    v_category := p_category::tenant_request_category;
  exception when invalid_text_representation then
    v_category := 'other';
  end;

  insert into tenant_requests (contract_id, category, description)
  values (v_contract_id, v_category, trim(p_description));

  return jsonb_build_object('ok', true, 'message', 'Đã gửi yêu cầu. Chủ nhà trọ sẽ xem và phản hồi sớm.');
end;
$$;

revoke all on function tenant_portal_submit_request(text, text, text, text) from public;
grant execute on function tenant_portal_submit_request(text, text, text, text) to anon, authenticated;
