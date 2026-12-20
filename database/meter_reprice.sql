-- Tính lại tiền điện/nước của hóa đơn đã lập theo đơn giá đang có hiệu lực.
-- Chạy sau meter_entry_edits.sql. An toàn khi chạy lại.
--
-- Hóa đơn giữ đơn giá tại lúc lập. Khi chủ trọ sửa giá (ví dụ nhập nhầm), hàm
-- này cho xem trước và áp đơn giá mới cho dòng tiền điện/nước tính theo đồng
-- hồ của các hóa đơn từ một kỳ trở đi. Đơn giá áp dụng cho mỗi hóa đơn là giá
-- có hiệu lực đầu kỳ của hóa đơn đó (giống lúc lập hóa đơn). Không cho giảm hóa
-- đơn xuống dưới số tiền đã thu; khoản thu không bị đụng tới.
begin;
do $$ begin
  if to_regprocedure('public.correct_meter_reading(uuid,meter_type,date,numeric,numeric,text,boolean)') is null then
    raise exception 'MISSING_PREREQUISITE: cài meter_entry_edits.sql trước.';
  end if;
end $$;

create or replace function public.reprice_meter_invoices(
  p_property_id uuid, p_from date, p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare inv record; it record; v_rate bigint; v_new_total bigint; v_lines jsonb;
  v_blocked boolean; v_out jsonb := '[]'::jsonb; v_changes jsonb;
begin
  if p_from is null or p_from <> date_trunc('month', p_from)::date then
    raise exception 'Kỳ phải là ngày đầu tháng.';
  end if;
  perform 1 from public.properties where id = p_property_id and deleted_at is null for update;
  if not found or auth.uid() is null or not public.is_property_owner(p_property_id) then
    raise exception 'Chỉ chủ trọ được tính lại hóa đơn đã lập.' using errcode = '42501';
  end if;

  for inv in
    select i.*, r.code as room_code from public.invoices i
      join public.rooms r on r.id = i.room_id
     where r.property_id = p_property_id and i.period_month >= p_from and i.status <> 'void'
     order by i.period_month, r.code, i.id
     for update of i
  loop
    v_new_total := inv.total; v_lines := '[]'::jsonb; v_changes := '[]'::jsonb;
    for it in
      select * from public.invoice_items
       where invoice_id = inv.id and item_type in ('electricity', 'water')
         and description ~ '^Tiền (điện|nước) \('
       order by item_type, id
    loop
      select unit_price into v_rate from public.property_rates
       where property_id = p_property_id and meter_type = it.item_type::text::meter_type
         and effective_from <= inv.period_month
       order by effective_from desc, created_at desc, id desc limit 1;
      if v_rate is null or v_rate = it.unit_price then continue; end if;
      v_new_total := v_new_total - it.amount + round(it.quantity * v_rate)::bigint;
      v_lines := v_lines || jsonb_build_object('item_type', it.item_type, 'quantity', it.quantity,
        'old_price', it.unit_price, 'new_price', v_rate);
      v_changes := v_changes || jsonb_build_object('id', it.id, 'price', v_rate);
    end loop;
    if jsonb_array_length(v_lines) = 0 then continue; end if;
    v_blocked := inv.paid_amount > v_new_total;
    if p_apply and not v_blocked then
      update public.invoice_items ii set unit_price = (c->>'price')::bigint
        from jsonb_array_elements(v_changes) c
       where ii.id = (c->>'id')::uuid;
    end if;
    v_out := v_out || jsonb_build_object(
      'invoice_id', inv.id, 'room_code', inv.room_code, 'period_month', inv.period_month,
      'old_total', inv.total, 'new_total', v_new_total, 'paid_amount', inv.paid_amount,
      'blocked', v_blocked, 'lines', v_lines);
  end loop;
  return jsonb_build_object('applied', p_apply, 'invoices', v_out);
end $$;
revoke all on function public.reprice_meter_invoices(uuid, date, boolean) from public, anon;
grant execute on function public.reprice_meter_invoices(uuid, date, boolean) to authenticated;

notify pgrst, 'reload schema';
commit;
