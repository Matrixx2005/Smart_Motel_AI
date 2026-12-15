-- =========================================================
-- Tự động đồng bộ contracts.deposit_status theo tổng tiền cọc đã
-- hoàn (payments.kind = 'deposit_refund') — tính năng "Luồng thu/hoàn
-- tiền cọc". Chạy SAU supabase_migration.sql + rls_policies_part2.sql
-- (đã chạy từ trước).
--
-- KHÔNG tính payments.kind = 'deposit' (ghi nhận thu cọc): số tiền cọc
-- PHẢI hoàn đã cố định ngay từ contracts.deposit_amount lúc tạo hợp
-- đồng — ghi nhận thu cọc chỉ là biên nhận lưu lại, không ảnh hưởng
-- trạng thái. Chỉ deposit_refund (tiền đã trả lại người thuê) mới làm
-- đổi deposit_status, viết theo đúng mẫu `recalc_invoice_after_payment`
-- (migration gốc) đã dùng để tự tính paid_amount/status cho hóa đơn.
-- =========================================================

create or replace function recalc_deposit_status_after_payment()
returns trigger as $$
declare
  v_contract_id uuid;
  v_deposit_amount bigint;
  v_refunded bigint;
begin
  v_contract_id := coalesce(new.contract_id, old.contract_id);

  select deposit_amount into v_deposit_amount
  from contracts
  where id = v_contract_id;

  if v_deposit_amount is null then
    return coalesce(new, old);
  end if;

  select coalesce(sum(amount), 0) into v_refunded
  from payments
  where contract_id = v_contract_id and kind = 'deposit_refund';

  update contracts
  set deposit_status = case
    when v_refunded <= 0 then 'held'
    when v_deposit_amount > 0 and v_refunded >= v_deposit_amount then 'refunded'
    else 'partially_refunded'
  end
  where id = v_contract_id;

  return coalesce(new, old);
end;
$$ language plpgsql;

drop trigger if exists trg_payments_recalc_deposit_insert on payments;
create trigger trg_payments_recalc_deposit_insert
  after insert on payments
  for each row
  when (new.kind = 'deposit_refund')
  execute function recalc_deposit_status_after_payment();

drop trigger if exists trg_payments_recalc_deposit_update on payments;
create trigger trg_payments_recalc_deposit_update
  after update on payments
  for each row
  when (new.kind = 'deposit_refund' or old.kind = 'deposit_refund')
  execute function recalc_deposit_status_after_payment();

drop trigger if exists trg_payments_recalc_deposit_delete on payments;
create trigger trg_payments_recalc_deposit_delete
  after delete on payments
  for each row
  when (old.kind = 'deposit_refund')
  execute function recalc_deposit_status_after_payment();
