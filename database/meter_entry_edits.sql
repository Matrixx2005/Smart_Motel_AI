-- Sửa trực tiếp chỉ số đã lưu trên bảng nhập, kèm lý do.
-- Chạy sau meter_corrections.sql. An toàn khi chạy lại.
--
-- - Mọi thành viên được sửa số đầu/số cuối đã lưu (phải ghi lý do, có nhật ký);
--   chỉ số đã dùng trong hóa đơn phát hành vẫn chỉ chủ trọ được sửa.
-- - Bảng nhập trả về số lần chỉnh sửa và lần sửa gần nhất của từng chỉ số để
--   hiện nhãn "Đã chỉnh sửa".
-- - Số cuối tháng trước vẫn tự thành số đầu tháng sau; người dùng có thể sửa số
--   đầu (lưu thành số đầu nhập tay).
begin;
do $$ begin
  if to_regprocedure('public.correct_meter_reading(uuid,meter_type,date,numeric,numeric,text,boolean)') is null
     or to_regclass('public.meter_corrections') is null then
    raise exception 'MISSING_PREREQUISITE: cài meter_corrections.sql trước.';
  end if;
end $$;

-- Sửa chỉ số đã lưu của một phòng/loại/kỳ, kèm lý do. Mọi thành viên được sửa;
-- nếu chỉ số đã dùng trong hóa đơn phát hành (kỳ này, hoặc kỳ sau khi số đầu kỳ
-- sau lấy từ số cuối này) thì chỉ chủ trọ được sửa.
-- p_start NULL = số đầu tự lấy từ lần ghi trước.
-- p_apply = false: chỉ xem trước (mọi thay đổi được hoàn tác), trả về ảnh
-- hưởng tới từng hóa đơn. p_apply = true: lưu thật và ghi nhật ký.
create or replace function public.correct_meter_reading(
  p_room_id uuid, p_type meter_type, p_period date,
  p_end numeric, p_start numeric, p_reason text, p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_property uuid; v_code text; m public.meter_readings; v_prev numeric; v_manual numeric;
  v_old_start numeric; v_new_start numeric; v_next record; v_periods date[]; v_q date;
  inv public.invoices; it public.invoice_items; rd public.meter_readings; v_s numeric; v_qty numeric;
  v_new_amount bigint; v_new_total bigint; v_invoices jsonb := '[]'::jsonb; v_result jsonb;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); v_label text;
begin
  if p_period is null or p_period <> date_trunc('month', p_period)::date then
    raise exception 'Kỳ phải là ngày đầu tháng.';
  end if;
  select property_id, code into v_property, v_code from public.rooms
   where id = p_room_id and deleted_at is null for update;
  if auth.uid() is null or v_property is null or not public.is_property_member(v_property) then
    raise exception 'Bạn không có quyền sửa chỉ số.' using errcode = '42501';
  end if;
  if p_end is null or p_end < 0 or p_end = 'NaN'::numeric or p_start < 0 or p_start = 'NaN'::numeric then
    raise exception 'Chỉ số phải là số không âm.';
  end if;
  if p_apply and (v_reason is null or char_length(v_reason) < 3) then
    raise exception 'Cần ghi lý do sửa (ít nhất 3 ký tự).';
  end if;
  if char_length(v_reason) > 300 then raise exception 'Cần ghi lý do ngắn hơn 300 ký tự.'; end if;
  select * into m from public.meter_readings
   where room_id = p_room_id and meter_type = p_type and period_month = p_period for update;
  if not found then
    raise exception 'Chưa có chỉ số kỳ này; hãy nhập ở bảng chỉ số.';
  end if;
  v_prev := public.meter_previous_value(p_room_id, p_type, p_period);
  v_old_start := coalesce(m.start_value, v_prev);
  -- Số đầu bằng số cuối lần trước thì giữ chuỗi tự động (không lưu nhập tay).
  v_manual := case when p_start is null or p_start = v_prev then null else p_start end;
  v_new_start := coalesce(v_manual, v_prev);
  if v_new_start is null then
    raise exception 'Cần nhập số đầu kỳ (chưa có lần ghi trước).';
  end if;
  if p_end < v_new_start then raise exception 'Chỉ số cuối phải lớn hơn hoặc bằng số đầu kỳ.'; end if;
  if p_apply and p_end = m.reading_value and v_manual is not distinct from m.start_value then
    raise exception 'Chỉ số không thay đổi.';
  end if;
  select period_month, start_value into v_next from public.meter_readings
   where room_id = p_room_id and meter_type = p_type and period_month > p_period
   order by period_month limit 1;
  v_periods := array[p_period];
  if v_next.period_month is not null and v_next.start_value is null then
    v_periods := v_periods || v_next.period_month;
  end if;
  v_label := case when p_type = 'electricity' then 'Tiền điện' else 'Tiền nước' end;
  -- Chỉ số đã dùng trong hóa đơn phát hành: chỉ chủ trọ được sửa.
  if exists (select 1 from public.invoices where room_id = p_room_id
               and period_month = any(v_periods) and status not in ('draft', 'void'))
     and not public.is_property_owner(v_property) then
    raise exception 'Chỉ chủ trọ được sửa chỉ số đã lập hóa đơn.';
  end if;

  begin
    perform set_config('motel.meter_correction', 'on', true);
    update public.meter_readings set reading_value = p_end, start_value = v_manual where id = m.id;
    perform set_config('motel.meter_correction', 'off', true);

    foreach v_q in array v_periods loop
      select * into rd from public.meter_readings
       where room_id = p_room_id and meter_type = p_type and period_month = v_q;
      v_s := coalesce(rd.start_value, public.meter_previous_value(p_room_id, p_type, v_q));
      v_qty := rd.reading_value - v_s;
      for inv in select * from public.invoices
          where room_id = p_room_id and period_month = v_q and status <> 'void'
          order by created_at for update loop
        select * into it from public.invoice_items
         where invoice_id = inv.id and item_type = p_type::text::invoice_item_type
           and description like v_label || ' (%'
         order by id limit 1;
        if not found then continue; end if;
        v_new_amount := round(v_qty * it.unit_price);
        v_new_total := inv.total - it.amount + v_new_amount;
        if inv.paid_amount > v_new_total then
          raise exception 'Không thể giảm: hóa đơn tháng %/% đã thu % đ, nhiều hơn tổng mới % đ. Điều chỉnh khoản thu trước.',
            extract(month from v_q)::int, extract(year from v_q)::int,
            replace(to_char(inv.paid_amount, 'FM999,999,999,990'), ',', '.'),
            replace(to_char(v_new_total, 'FM999,999,999,990'), ',', '.');
        end if;
        update public.invoice_items
           set quantity = v_qty, description = format('%s (%s → %s)', v_label, v_s, rd.reading_value)
         where id = it.id;
        v_invoices := v_invoices || jsonb_build_object(
          'invoice_id', inv.id, 'period_month', v_q, 'status', inv.status,
          'unit_price', it.unit_price,
          'old_quantity', it.quantity, 'new_quantity', v_qty,
          'old_total', inv.total, 'new_total', v_new_total, 'paid_amount', inv.paid_amount);
      end loop;
    end loop;

    v_result := jsonb_build_object(
      'room_code', v_code, 'meter_type', p_type, 'period_month', p_period,
      'old_start', v_old_start, 'old_end', m.reading_value,
      'new_start', v_new_start, 'new_end', p_end, 'manual_start', v_manual is not null,
      'invoices', v_invoices, 'applied', p_apply);

    if not p_apply then
      raise exception 'MOTEL_PREVIEW_ROLLBACK';
    end if;
    insert into public.meter_corrections(property_id, room_id, meter_type, period_month,
      old_start, old_end, new_start, new_end, reason, invoices, corrected_by)
    values (v_property, p_room_id, p_type, p_period, v_old_start, m.reading_value,
      v_new_start, p_end, v_reason, v_invoices, auth.uid());
  exception when others then
    perform set_config('motel.meter_correction', 'off', true);
    if sqlerrm = 'MOTEL_PREVIEW_ROLLBACK' then return v_result; end if;
    raise;
  end;
  return v_result;
end $$;
revoke all on function public.correct_meter_reading(uuid, meter_type, date, numeric, numeric, text, boolean) from public, anon;
grant execute on function public.correct_meter_reading(uuid, meter_type, date, numeric, numeric, text, boolean) to authenticated;

-- Bảng nhập chỉ số của một kỳ (như meter_start_readings.sql) kèm lần chỉnh sửa
-- gần nhất của từng chỉ số.
create or replace function public.meter_entry_sheet(p_property_id uuid, p_period date)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_end date;
begin
  if auth.uid() is null or not coalesce(public.is_property_member(p_property_id), false) then
    raise exception 'Bạn không có quyền xem chỉ số.' using errcode = '42501';
  end if;
  if p_period is null or p_period <> date_trunc('month', p_period)::date then
    raise exception 'Kỳ phải là ngày đầu tháng.';
  end if;
  v_end := (p_period + interval '1 month - 1 day')::date;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'room_id', rm.id, 'room_code', rm.code, 'floor', rm.floor,
      'has_contract', rm.has_contract,
      'locked', exists (select 1 from public.invoices i where i.room_id = rm.id
                         and i.period_month = p_period and i.status not in ('draft', 'void')),
      'meters', (
        select jsonb_agg(jsonb_build_object(
          'meter_type', t.mt,
          'current_value', cur.reading_value,
          'start_value', cur.start_value,
          'previous_value', prev.reading_value,
          'previous_period', prev.period_month,
          'recorded_at', cur.recorded_at,
          'correction_count', (select count(*) from public.meter_corrections mc
                                where mc.room_id = rm.id and mc.meter_type = t.mt and mc.period_month = p_period),
          'last_correction', (select jsonb_build_object('reason', mc.reason, 'created_at', mc.created_at,
                                       'by', coalesce(nullif(btrim(u.full_name), ''), 'Người quản lý'))
                                from public.meter_corrections mc left join public.users u on u.id = mc.corrected_by
                               where mc.room_id = rm.id and mc.meter_type = t.mt and mc.period_month = p_period
                               order by mc.created_at desc limit 1)) order by t.mt)
        from unnest(array['electricity'::meter_type, 'water'::meter_type]) t(mt)
        left join public.meter_readings cur on cur.room_id = rm.id and cur.meter_type = t.mt and cur.period_month = p_period
        left join lateral (
          select x.reading_value, x.period_month from public.meter_readings x
           where x.room_id = rm.id and x.meter_type = t.mt and x.period_month < p_period
           order by x.period_month desc limit 1) prev on true)
    ) order by rm.floor nulls last, rm.code)
    from (
      select r.id, r.code, r.floor,
             exists (select 1 from public.contracts c where c.room_id = r.id and c.start_date <= v_end
                       and (c.status = 'active' or (c.ended_at is not null and c.ended_at >= p_period))) as has_contract
        from public.rooms r
       where r.property_id = p_property_id and r.deleted_at is null
    ) rm
    where rm.has_contract or exists (select 1 from public.meter_readings m
                                      where m.room_id = rm.id and m.period_month = p_period)
  ), '[]'::jsonb);
end $$;
revoke all on function public.meter_entry_sheet(uuid, date) from public, anon;
grant execute on function public.meter_entry_sheet(uuid, date) to authenticated;

notify pgrst, 'reload schema';
commit;
