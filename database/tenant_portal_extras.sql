-- =========================================================
-- Trải nghiệm người thuê (phần 3) — chạy SAU
-- `database/tenant_portal_requests.sql`. Thêm:
-- 1. SĐT liên hệ nhà trọ (luôn hiện, không phải thông tin tài chính).
-- 2. Lịch sử thanh toán thực tế + chi tiết chỉ số điện nước + danh
--    sách dịch vụ đang dùng trong RPC tra cứu (phần tiền/chỉ số vẫn
--    ẨN khi tenant_portal_show_billing = false, giống mục 32.1).
-- 3. Người thuê gửi kèm 1 ảnh khi gửi yêu cầu (Storage bucket mới).
-- 4. Thêm loại yêu cầu "Đề xuất dịch vụ/tiện ích".
-- =========================================================

-- ---------------------------------------------------------
-- 1. SĐT liên hệ nhà trọ — hiện LUÔN ở cổng tra cứu (không gắn với
--    tenant_portal_show_billing, vì đây không phải số liệu tài chính).
-- ---------------------------------------------------------

alter table properties add column if not exists contact_phone text;

comment on column properties.contact_phone is
  'SĐT liên hệ hiện ở cổng /tra-cuu cho người thuê (ví dụ SĐT chủ trọ '
  'hoặc quản lý) — khác với SĐT đăng nhập/tài khoản, chỉ để hiển thị.';

-- ---------------------------------------------------------
-- 2. Thêm loại yêu cầu "Đề xuất dịch vụ/tiện ích".
-- ---------------------------------------------------------

alter type tenant_request_category add value if not exists 'amenity_suggestion';

-- ---------------------------------------------------------
-- 3. Ảnh đính kèm khi gửi yêu cầu — metadata lưu trên tenant_requests,
--    file ảnh thật nằm trong Storage bucket 'tenant-request-photos'.
-- ---------------------------------------------------------

alter table tenant_requests add column if not exists photo_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'tenant-request-photos', 'tenant-request-photos', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- GIỚI HẠN BẢO MẬT (giống tinh thần đã ghi ở tenant_portal_lookup.sql):
-- người thuê gửi yêu cầu KHÔNG đăng nhập (vai trò `anon`), và ảnh phải
-- upload LÊN TRƯỚC khi có dòng tenant_requests tương ứng (chưa có id
-- để đối chiếu) — nên chính sách INSERT ở đây CHỈ kiểm tra đúng
-- bucket, không đối chiếu được với hợp đồng/nhà trọ cụ thể. Nghĩa là
-- về lý thuyết, ai có địa chỉ ứng dụng cũng upload được ảnh vào bucket
-- này (bị giới hạn 5MB, chỉ nhận ảnh) dù không gửi yêu cầu nào theo
-- sau — tương tự giới hạn đã nêu ở tenant_portal_lookup. Chủ trọ/quản
-- lý chỉ XEM được ảnh đã thực sự gắn vào một yêu cầu của ĐÚNG nhà trọ
-- họ quản lý (policy SELECT dưới đây đối chiếu qua tenant_requests.photo_path).
drop policy if exists tenant_request_photos_storage_insert on storage.objects;
create policy tenant_request_photos_storage_insert on storage.objects
  for insert with check (bucket_id = 'tenant-request-photos');

drop policy if exists tenant_request_photos_storage_select on storage.objects;
create policy tenant_request_photos_storage_select on storage.objects
  for select using (
    bucket_id = 'tenant-request-photos'
    and exists (
      select 1 from tenant_requests tr
      join contracts c on c.id = tr.contract_id
      join rooms r on r.id = c.room_id
      where tr.photo_path = storage.objects.name
        and is_property_member(r.property_id)
    )
  );

drop policy if exists tenant_request_photos_storage_delete on storage.objects;
create policy tenant_request_photos_storage_delete on storage.objects
  for delete using (
    bucket_id = 'tenant-request-photos'
    and exists (
      select 1 from tenant_requests tr
      join contracts c on c.id = tr.contract_id
      join rooms r on r.id = c.room_id
      where tr.photo_path = storage.objects.name
        and is_property_manager_or_owner(r.property_id)
    )
  );

-- ---------------------------------------------------------
-- 4. tenant_portal_submit_request — thêm p_photo_path (đường dẫn ảnh
--    ĐÃ upload lên Storage trước khi gọi hàm này). Đổi số lượng tham
--    số nên DROP bản cũ trước — CREATE OR REPLACE không thay được
--    hàm nếu danh sách tham số khác (sẽ tạo thêm 1 overload trùng
--    tên, PostgREST không gọi được vì không biết chọn bản nào).
-- ---------------------------------------------------------

drop function if exists tenant_portal_submit_request(text, text, text, text);

create or replace function tenant_portal_submit_request(
  p_room_code text,
  p_phone text,
  p_category text,
  p_description text,
  p_photo_path text default null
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

  insert into tenant_requests (contract_id, category, description, photo_path)
  values (v_contract_id, v_category, trim(p_description), p_photo_path);

  return jsonb_build_object('ok', true, 'message', 'Đã gửi yêu cầu. Chủ nhà trọ sẽ xem và phản hồi sớm.');
end;
$$;

revoke all on function tenant_portal_submit_request(text, text, text, text, text) from public;
grant execute on function tenant_portal_submit_request(text, text, text, text, text) to anon, authenticated;

-- ---------------------------------------------------------
-- 5. tenant_portal_lookup — thêm thông tin nhà trọ (tên/địa chỉ/SĐT
--    liên hệ, LUÔN trả), lịch sử thanh toán thực tế + chi tiết chỉ số
--    điện nước + danh sách dịch vụ đang dùng (phần tiền/chỉ số CHỈ trả
--    khi tenant_portal_show_billing = true — vẫn ẨN Ở TẦNG SQL như
--    mục 32.1, không đổi cách đó). Vẫn 2 tham số như cũ nên CREATE OR
--    REPLACE bình thường, không cần drop.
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
    'property', jsonb_build_object(
      'name', p.name,
      'address', p.address,
      'contact_phone', p.contact_phone
    ),
    'contract', jsonb_build_object(
      'id', c.id,
      'room_code', r.code,
      'start_date', c.start_date,
      'end_date', c.end_date,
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
    -- Lịch sử thanh toán THỰC TẾ (tối đa 12 lần gần nhất) — khác với
    -- trạng thái hóa đơn ở trên, đây là các dòng `payments` thật (thu
    -- hóa đơn/thu cọc/hoàn cọc), giống tinh thần "Sổ quỹ" (mục 31.2)
    -- nhưng chỉ cho MỘT hợp đồng.
    'payments', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'kind', pay.kind,
        'amount', pay.amount,
        'method', pay.method,
        'paid_at', pay.paid_at
      ) order by pay.paid_at desc), '[]'::jsonb)
      from (
        select * from payments
        where payments.contract_id = c.id
        order by paid_at desc
        limit 12
      ) pay
    ) end,
    -- Chi tiết chỉ số điện/nước đã ghi của PHÒNG này, tối đa 6 kỳ gần
    -- nhất mỗi loại — `previous_value`/`consumption` tính qua LAG theo
    -- đúng thứ tự kỳ (period_month), KHÔNG giới hạn 6 kỳ trước khi
    -- tính LAG (giới hạn sau, ở vòng ngoài) để kỳ thứ 6 vẫn có đủ chỉ
    -- số kỳ trước đó mà so sánh.
    'meter_readings', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'meter_type', x.meter_type,
        'period_month', x.period_month,
        'reading_value', x.reading_value,
        'previous_value', x.prev_value,
        'consumption', case when x.prev_value is null then null else x.reading_value - x.prev_value end
      ) order by x.period_month desc, x.meter_type), '[]'::jsonb)
      from (
        select
          meter_type, period_month, reading_value,
          lag(reading_value) over (partition by meter_type order by period_month) as prev_value,
          row_number() over (partition by meter_type order by period_month desc) as rn
        from meter_readings
        where room_id = r.id
      ) x
      where x.rn <= 6
    ) end,
    -- Dịch vụ đang gán cho hợp đồng — TÊN/số lượng luôn hiện (giống
    -- tiện nghi phòng, không phải số liệu tài chính nhạy cảm), đơn
    -- giá/thành tiền chỉ hiện khi tenant_portal_show_billing = true.
    'services', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'name', ps.name,
        'billing_type', ps.billing_type,
        'quantity', cs.quantity,
        'unit_price', case when v_show_billing then ps.unit_price else null end,
        'amount', case when v_show_billing then ps.unit_price * cs.quantity else null end,
        'is_active', ps.is_active
      )), '[]'::jsonb)
      from contract_services cs
      join property_services ps on ps.id = cs.service_id
      where cs.contract_id = c.id
    ),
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
  join properties p on p.id = r.property_id
  where c.id = v_contract_id;

  return v_result;
end;
$$;

revoke all on function tenant_portal_lookup(text, text) from public;
grant execute on function tenant_portal_lookup(text, text) to anon, authenticated;
