-- Mở khóa và sửa chỉ số điện/nước đã dùng trong hóa đơn phát hành.
-- Chạy sau meter_start_readings.sql. An toàn khi chạy lại.
--
-- Chỉ CHỦ TRỌ (owner) được sửa, phải ghi lý do. Một lần sửa chạy trong một
-- transaction: cập nhật chỉ số, tính lại dòng tiền điện/nước của hóa đơn kỳ đó
-- và của hóa đơn kỳ sau nếu số đầu kỳ sau lấy từ số cuối này, rồi ghi nhật ký.
-- Không cho giảm hóa đơn xuống dưới số tiền đã thu; khoản thu không bị đụng tới.
begin;
do $$ begin
  if to_regprocedure('public.meter_entry_sheet(uuid,date)') is null
     or to_regprocedure('public.meter_previous_value(uuid,meter_type,date)') is null then
    raise exception 'MISSING_PREREQUISITE: cài meter_start_readings.sql trước.';
  end if;
end $$;

create table if not exists public.meter_corrections (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references public.properties(id),
  room_id uuid not null references public.rooms(id),
  meter_type meter_type not null,
  period_month date not null,
  old_start numeric(10,2),
  old_end numeric(10,2) not null,
  new_start numeric(10,2),
  new_end numeric(10,2) not null,
  reason text not null check (char_length(reason) between 3 and 300),
  invoices jsonb not null default '[]'::jsonb,
  corrected_by uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_meter_corrections_room
  on public.meter_corrections(room_id, meter_type, period_month desc, created_at desc);
alter table public.meter_corrections enable row level security;
revoke all on public.meter_corrections from public, anon, authenticated;

-- Giống bản trong meter_start_readings.sql, thêm một ngoại lệ: khi chính
-- correct_meter_reading đang sửa (cờ giao dịch motel.meter_correction) thì bỏ
-- qua khóa hóa đơn, vì hàm đó tự tính lại các hóa đơn liên quan. Các kiểm tra
-- thứ tự và số không âm vẫn áp dụng.
create or replace function public.guard_meter_reading()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_room uuid := case when tg_op = 'DELETE' then old.room_id else new.room_id end;
  v_period date := case when tg_op = 'DELETE' then old.period_month else new.period_month end;
  v_type meter_type := case when tg_op = 'DELETE' then old.meter_type else new.meter_type end;
  v_property uuid; v_prev numeric; v_start numeric; v_next record;
  v_correcting boolean := tg_op = 'UPDATE'
    and coalesce(current_setting('motel.meter_correction', true), '') = 'on';
begin
  select property_id into v_property from public.rooms where id = v_room for update;
  if auth.uid() is null or not public.is_property_member(v_property) then
    raise exception 'Bạn không có quyền ghi chỉ số.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and (new.room_id <> old.room_id or new.meter_type <> old.meter_type or new.period_month <> old.period_month) then
    raise exception 'Không được chuyển chỉ số sang phòng hoặc kỳ khác.';
  end if;
  if tg_op = 'UPDATE' and new.reading_value = old.reading_value
     and new.start_value is not distinct from old.start_value then
    return new;
  end if;
  select period_month, reading_value, start_value into v_next from public.meter_readings
   where room_id = v_room and meter_type = v_type and period_month > v_period
   order by period_month limit 1;
  if not v_correcting and exists (select 1 from public.invoices where room_id = v_room
      and (period_month in (v_period, (v_period + interval '1 month')::date)
           or (v_next.period_month is not null and v_next.start_value is null and period_month = v_next.period_month))
      and status not in ('draft', 'void')) then
    raise exception 'Chỉ số đã dùng trong hóa đơn phát hành. Đối soát hóa đơn trước khi sửa hoặc xóa.';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  if new.reading_value < 0 or new.reading_value = 'NaN'::numeric
     or new.start_value < 0 or new.start_value = 'NaN'::numeric then
    raise exception 'Chỉ số phải là số không âm.';
  end if;
  v_prev := public.meter_previous_value(v_room, v_type, v_period);
  v_start := coalesce(new.start_value, v_prev);
  if new.start_value is not null and new.reading_value < new.start_value then
    raise exception 'Số cuối phải lớn hơn hoặc bằng số đầu kỳ.';
  end if;
  if new.reading_value < v_start
     or (v_next.period_month is not null and v_next.start_value is null and new.reading_value > v_next.reading_value) then
    raise exception 'Chỉ số không khớp thứ tự tháng trước/tháng sau. Kiểm tra lại đồng hồ.';
  end if;
  new.recorded_by := auth.uid();
  return new;
end $$;
revoke all on function public.guard_meter_reading() from public, anon, authenticated;

-- Sửa chỉ số một phòng/loại/kỳ. p_start NULL = số đầu tự lấy từ lần ghi trước.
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
  if auth.uid() is null or v_property is null or not public.is_property_owner(v_property) then
    raise exception 'Chỉ chủ trọ được mở khóa và sửa chỉ số đã lập hóa đơn.' using errcode = '42501';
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

-- Lịch sử sửa của một phòng/loại đồng hồ, mới nhất trước. Mọi thành viên xem được.
create or replace function public.meter_correction_history(p_room_id uuid, p_type meter_type)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_property uuid;
begin
  select property_id into v_property from public.rooms where id = p_room_id;
  if auth.uid() is null or v_property is null or not public.is_property_member(v_property) then
    raise exception 'Bạn không có quyền xem lịch sử chỉ số.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id, 'period_month', c.period_month,
      'old_start', c.old_start, 'old_end', c.old_end,
      'new_start', c.new_start, 'new_end', c.new_end,
      'reason', c.reason, 'invoices', c.invoices, 'created_at', c.created_at,
      'corrected_by_name', coalesce(nullif(btrim(u.full_name), ''), 'Chủ trọ')) order by c.created_at desc)
    from (select * from public.meter_corrections
           where room_id = p_room_id and meter_type = p_type
           order by created_at desc limit 50) c
    left join public.users u on u.id = c.corrected_by), '[]'::jsonb);
end $$;
revoke all on function public.meter_correction_history(uuid, meter_type) from public, anon;
grant execute on function public.meter_correction_history(uuid, meter_type) to authenticated;

notify pgrst, 'reload schema';
commit;
