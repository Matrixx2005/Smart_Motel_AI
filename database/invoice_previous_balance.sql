-- ============================================================
-- Tự động tính `invoices.previous_balance` (công nợ dồn từ các kỳ
-- trước) khi tạo hóa đơn mới — trước đây cột này luôn giữ mặc định 0,
-- ghi rõ là giới hạn đã biết trong README mục 12.
--
-- Định nghĩa: previous_balance của một hóa đơn mới = tổng còn lại
-- (total - paid_amount) của MỌI hóa đơn TRƯỚC ĐÓ (period_month nhỏ
-- hơn) của CÙNG hợp đồng, miễn hóa đơn đó chưa trả xong
-- (status IN ('issued','partially_paid','overdue')) — cộng dồn nếu
-- có nhiều kỳ chưa trả liên tiếp, không chỉ lấy đúng 1 kỳ liền trước.
--
-- Tính TRƯỚC KHI insert (before insert, không phải sau), vì
-- trigger có sẵn `recalc_invoice_subtotal` (database/billing_setup.sql)
-- chạy SAU khi invoice_items được thêm và đọc lại previous_balance từ
-- bảng invoices để tính total = subtotal + previous_balance — nên
-- previous_balance phải có giá trị đúng TRƯỚC thời điểm đó.
--
-- Chỉ tính một lần lúc TẠO hóa đơn (before insert), không tính lại
-- khi sửa sau đó — giống cách hóa đơn giấy hoạt động trong thực tế:
-- previous_balance là ảnh chụp công nợ tại thời điểm phát hành, các
-- khoản thanh toán về sau chỉ làm giảm `paid_amount` của từng hóa đơn
-- liên quan, không viết lại previous_balance của hóa đơn đã phát hành.

create or replace function set_invoice_previous_balance()
returns trigger as $$
declare
  v_balance bigint;
begin
  select coalesce(sum(total - paid_amount), 0) into v_balance
  from invoices
  where contract_id = new.contract_id
    and period_month < new.period_month
    and status in ('issued', 'partially_paid', 'overdue');

  new.previous_balance := greatest(v_balance, 0);
  new.total := coalesce(new.subtotal, 0) + new.previous_balance;
  return new;
end;
$$ language plpgsql;

drop trigger if exists trg_invoices_set_previous_balance on invoices;

create trigger trg_invoices_set_previous_balance
  before insert on invoices
  for each row
  execute function set_invoice_previous_balance();
