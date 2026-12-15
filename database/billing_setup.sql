-- ============================================================
-- Cấu hình cách tính tiền nước + tự động tính tổng tiền hóa đơn
-- ============================================================
--
-- 1) Tiền điện: LUÔN tính theo chỉ số đồng hồ riêng từng phòng.
--      Tiền điện = (chỉ số mới - chỉ số cũ) × đơn giá (đ/kWh)
--    Đơn giá điện lưu trong bảng `property_rates` (meter_type =
--    'electricity', đã có sẵn từ migration gốc) — không cần cột mới.
--
-- 2) Tiền nước: chủ nhà trọ CHỌN 1 trong 3 cách tính cho cả nhà trọ:
--      a) 'per_m3'        — theo đồng hồ nước riêng từng phòng, y hệt
--                            công thức tiền điện (đơn giá lưu trong
--                            `property_rates`, meter_type = 'water',
--                            cũng đã có sẵn, không cần cột mới).
--      b) 'per_person'     — khoán theo đầu người đang ở trong phòng:
--                            Tiền nước = số người × water_price_per_person
--      c) 'flat_per_room'  — khoán cố định theo phòng, không phụ
--                            thuộc số người hay chỉ số:
--                            Tiền nước = water_flat_price
--    3 cột mới dưới đây lưu lựa chọn này + 2 mức giá khoán.

do $$ begin
  create type water_billing_method as enum ('per_m3', 'per_person', 'flat_per_room');
exception
  when duplicate_object then null;
end $$;

alter table properties
  add column if not exists water_billing_method water_billing_method not null default 'per_m3',
  add column if not exists water_price_per_person bigint,
  add column if not exists water_flat_price bigint;

-- ============================================================
-- Tự động tính lại invoices.subtotal / invoices.total mỗi khi
-- invoice_items thay đổi (thêm/sửa/xóa dòng), giống cách
-- `recalc_invoice_after_payment` đã tự tính paid_amount/status khi có
-- thanh toán mới. Nhờ vậy app KHÔNG cần tự cộng tổng ở phía Flutter —
-- tránh lệch số nếu quên cập nhật ở đâu đó.
--
-- `invoices.previous_balance` (nợ kỳ trước, nếu có) được giữ nguyên,
-- không tính ở bước này — tính năng "công nợ" sẽ cập nhật cột này ở
-- bước sau.
--
-- Không dùng SECURITY DEFINER: người tạo/sửa/xóa invoice_items (đã
-- qua RLS insert/update/delete của chính bảng đó, yêu cầu là
-- manager/owner của nhà trọ) luôn có quyền UPDATE bảng `invoices`
-- tương ứng (RLS `invoices_update` cũng yêu cầu đúng điều kiện đó),
-- nên trigger chạy dưới quyền họ vẫn thành công.

create or replace function recalc_invoice_subtotal()
returns trigger as $$
declare
  v_invoice_id uuid;
  v_subtotal bigint;
  v_previous_balance bigint;
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);
  if v_invoice_id is null then
    return coalesce(new, old);
  end if;

  select coalesce(sum(amount), 0) into v_subtotal
  from invoice_items
  where invoice_id = v_invoice_id;

  select previous_balance into v_previous_balance
  from invoices
  where id = v_invoice_id;

  update invoices
  set subtotal = v_subtotal,
      total = v_subtotal + coalesce(v_previous_balance, 0)
  where id = v_invoice_id
    and status <> 'void';

  return coalesce(new, old);
end;
$$ language plpgsql;

drop trigger if exists trg_invoice_items_recalc_invoice on invoice_items;

create trigger trg_invoice_items_recalc_invoice
  after insert or update or delete on invoice_items
  for each row
  execute function recalc_invoice_subtotal();
