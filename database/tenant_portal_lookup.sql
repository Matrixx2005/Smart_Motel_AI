-- =========================================================
-- Cổng người thuê (tenant portal) — tra cứu công khai bằng mã phòng
-- + số điện thoại, KHÔNG cần đăng nhập Supabase Auth (người thuê
-- chưa có tài khoản trong hệ thống này).
--
-- security definer để bỏ qua RLS một cách có kiểm soát: hàm chỉ trả
-- về dữ liệu của ĐÚNG hợp đồng khớp cả mã phòng VÀ số điện thoại đã
-- đăng ký cho người thuê đó — không cho liệt kê hay dò các hợp đồng
-- khác. `set search_path = public` để tránh search_path injection
-- (khuyến nghị chuẩn của Supabase cho hàm security definer).
--
-- GIỚI HẠN BẢO MẬT (xem thêm README mục "Cổng người thuê"): mã
-- phòng + số điện thoại KHÔNG phải xác thực mạnh — ai biết được cả
-- hai giá trị này đều tra cứu được. Mã phòng (`rooms.code`) cũng chỉ
-- duy nhất TRONG một nhà trọ (`unique (property_id, code)`), không
-- duy nhất toàn hệ thống — nếu hai nhà trọ khác nhau tình cờ có cùng
-- mã phòng VÀ có người thuê cùng số điện thoại (hiếm), hàm sẽ ưu
-- tiên hợp đồng active mới nhất. Phiên bản này KHÔNG trả về ảnh
-- phòng (room_photos) — xem ảnh cần Storage signed URL, mở cho
-- "anon" sẽ phải nới RLS của Storage, nằm ngoài phạm vi bản này.
-- =========================================================

create or replace function tenant_portal_lookup(p_room_code text, p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_contract_id uuid;
  v_result jsonb;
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
    return null;
  end if;

  select jsonb_build_object(
    'contract', jsonb_build_object(
      'id', c.id,
      'room_code', r.code,
      'start_date', c.start_date,
      'end_date', c.end_date,
      'monthly_rent', c.monthly_rent,
      'deposit_amount', c.deposit_amount,
      'deposit_status', c.deposit_status,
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
    'invoices', (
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
    )
  ) into v_result
  from contracts c
  join rooms r on r.id = c.room_id
  where c.id = v_contract_id;

  return v_result;
end;
$$;

-- Thu hồi quyền mặc định rồi chỉ cấp lại cho anon + authenticated —
-- đây là cách duy nhất một request KHÔNG đăng nhập (vai trò `anon`
-- của Supabase) gọi được hàm này, vì RLS của các bảng gốc vẫn chặn
-- "anon" đọc trực tiếp.
revoke all on function tenant_portal_lookup(text, text) from public;
grant execute on function tenant_portal_lookup(text, text) to anon, authenticated;
