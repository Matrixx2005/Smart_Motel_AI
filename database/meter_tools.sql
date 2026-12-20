-- Công cụ điện/nước: bổ sung dòng tiền điện/nước còn thiếu trong hóa đơn đã
-- lập, và ảnh chụp đồng hồ làm bằng chứng cho từng chỉ số.
-- Chạy sau meter_reprice.sql. An toàn khi chạy lại.
begin;
do $$ begin
  if to_regprocedure('public.reprice_meter_invoices(uuid,date,boolean)') is null
     or to_regprocedure('public.room_photo_room_id(text)') is null then
    raise exception 'MISSING_PREREQUISITE: cài meter_reprice.sql trước.';
  end if;
end $$;

-- 1. Hóa đơn có chỉ số đồng hồ nhưng thiếu dòng tiền điện/nước (thường do lập
-- hóa đơn trước khi ghi chỉ số). p_apply = false: chỉ liệt kê. p_apply = true:
-- thêm các dòng còn thiếu tính được (chỉ chủ trọ). Đơn giá là giá có hiệu lực
-- đầu kỳ của hóa đơn, giống lúc lập hóa đơn.
create or replace function public.fill_missing_meter_lines(
  p_property_id uuid, p_apply boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare p public.properties; inv record; v_type meter_type; rd public.meter_readings;
  v_start numeric; v_rate bigint; v_lines jsonb; v_add bigint; v_problem text;
  v_out jsonb := '[]'::jsonb; v_label text; v_reason text;
begin
  select * into p from public.properties where id = p_property_id and deleted_at is null;
  if not found or auth.uid() is null
     or not public.is_property_manager_or_owner(p_property_id) then
    raise exception 'Bạn không có quyền xem hóa đơn của nhà trọ này.' using errcode = '42501';
  end if;
  if p_apply and not public.is_property_owner(p_property_id) then
    raise exception 'Chỉ chủ trọ được bổ sung tiền điện/nước vào hóa đơn đã lập.' using errcode = '42501';
  end if;
  if p_apply then
    perform 1 from public.properties where id = p_property_id for update;
  end if;

  for inv in
    select i.*, r.code as room_code from public.invoices i
      join public.rooms r on r.id = i.room_id
     where r.property_id = p_property_id and i.status <> 'void'
     order by i.period_month, r.code, i.id
  loop
    v_lines := '[]'::jsonb; v_add := 0; v_problem := null;
    foreach v_type in array array['electricity'::meter_type, 'water'::meter_type] loop
      if v_type = 'water' and p.water_billing_method <> 'per_m3' then continue; end if;
      if exists (select 1 from public.invoice_items
                  where invoice_id = inv.id and item_type = v_type::text::invoice_item_type) then
        continue;
      end if;
      select * into rd from public.meter_readings
       where room_id = inv.room_id and meter_type = v_type and period_month = inv.period_month;
      if not found then continue; end if;
      v_label := case when v_type = 'electricity' then 'Tiền điện' else 'Tiền nước' end;
      v_start := coalesce(rd.start_value, public.meter_previous_value(inv.room_id, v_type, inv.period_month));
      select unit_price into v_rate from public.property_rates
       where property_id = p_property_id and meter_type = v_type and effective_from <= inv.period_month
       order by effective_from desc, created_at desc, id desc limit 1;
      -- Không đoán: thiếu số đầu, thiếu giá hay đồng hồ chạy lùi thì chỉ báo
      -- lý do (gộp đủ các lý do) để chủ trọ sửa chỉ số/giá rồi bổ sung lại.
      v_reason := null;
      if v_start is null then
        v_reason := 'thiếu số đầu kỳ ' || lower(substr(v_label, 6))
          || ' (nhập ở bảng chỉ số kỳ ' || to_char(inv.period_month, 'FMMM/YYYY') || ')';
      elsif rd.reading_value < v_start then
        v_reason := lower(substr(v_label, 6)) || ' số cuối ' || trim_scale(rd.reading_value)
          || ' nhỏ hơn số đầu ' || trim_scale(v_start) || ' (kiểm tra lại chỉ số)';
      end if;
      if v_rate is null then
        v_reason := coalesce(v_reason || ', ', '') || 'chưa cài đơn giá '
          || lower(substr(v_label, 6)) || ' cho kỳ ' || to_char(inv.period_month, 'FMMM/YYYY');
      end if;
      if v_reason is not null then
        v_problem := coalesce(v_problem || '; ', '') || v_reason;
        continue;
      end if;
      v_lines := v_lines || jsonb_build_object('item_type', v_type, 'start', v_start,
        'end', rd.reading_value, 'quantity', rd.reading_value - v_start, 'unit_price', v_rate,
        'amount', round((rd.reading_value - v_start) * v_rate)::bigint);
      v_add := v_add + round((rd.reading_value - v_start) * v_rate)::bigint;
      if p_apply then
        insert into public.invoice_items(invoice_id, item_type, description, quantity, unit_price)
        values (inv.id, v_type::text::invoice_item_type,
          format('%s (%s → %s)', v_label, trim_scale(v_start), trim_scale(rd.reading_value)),
          rd.reading_value - v_start, v_rate);
      end if;
    end loop;
    if jsonb_array_length(v_lines) = 0 and v_problem is null then continue; end if;
    v_out := v_out || jsonb_build_object(
      'invoice_id', inv.id, 'room_code', inv.room_code, 'period_month', inv.period_month,
      'status', inv.status, 'old_total', inv.total, 'new_total', inv.total + v_add,
      'paid_amount', inv.paid_amount, 'lines', v_lines, 'problem', v_problem);
  end loop;
  return jsonb_build_object('applied', p_apply, 'invoices', v_out);
end $$;
revoke all on function public.fill_missing_meter_lines(uuid, boolean) from public, anon;
grant execute on function public.fill_missing_meter_lines(uuid, boolean) to authenticated;

-- 2. Ảnh đồng hồ: bucket RIÊNG TƯ, xem qua signed URL. Đường dẫn
-- "{room_id}/{tên file}". Ai ghi được chỉ số (thành viên nhà trọ) thì gắn được
-- ảnh; chỉ quản lý/chủ trọ được xóa file.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('meter-photos', 'meter-photos', false, 8388608,
  array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists meter_photos_storage_select on storage.objects;
create policy meter_photos_storage_select on storage.objects
  for select using (
    bucket_id = 'meter-photos'
    and public.is_property_member(public.get_room_property(public.room_photo_room_id(name))));

drop policy if exists meter_photos_storage_insert on storage.objects;
create policy meter_photos_storage_insert on storage.objects
  for insert with check (
    bucket_id = 'meter-photos'
    and public.is_property_member(public.get_room_property(public.room_photo_room_id(name))));

drop policy if exists meter_photos_storage_delete on storage.objects;
create policy meter_photos_storage_delete on storage.objects
  for delete using (
    bucket_id = 'meter-photos'
    and public.is_property_manager_or_owner(public.get_room_property(public.room_photo_room_id(name))));

-- Gắn (p_path) hoặc gỡ (p_path NULL) ảnh của một chỉ số đã lưu. Trả về đường
-- dẫn ảnh cũ để ứng dụng dọn file. Không đổi số đồng hồ nên không bị khóa hóa đơn.
create or replace function public.set_meter_photo(
  p_room_id uuid, p_type meter_type, p_period date, p_path text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare v_property uuid; m public.meter_readings;
begin
  select property_id into v_property from public.rooms where id = p_room_id and deleted_at is null;
  if auth.uid() is null or v_property is null or not public.is_property_member(v_property) then
    raise exception 'Bạn không có quyền ghi chỉ số.' using errcode = '42501';
  end if;
  select * into m from public.meter_readings
   where room_id = p_room_id and meter_type = p_type and period_month = p_period for update;
  if not found then
    raise exception 'Chưa có chỉ số kỳ này. Lưu chỉ số trước khi gắn ảnh.';
  end if;
  if p_path is not null and (p_path not like p_room_id::text || '/%'
      or not exists (select 1 from storage.objects where bucket_id = 'meter-photos' and name = p_path)) then
    raise exception 'Không tìm thấy ảnh vừa tải lên. Vui lòng chụp lại.';
  end if;
  update public.meter_readings set photo_url = p_path where id = m.id;
  return m.photo_url;
end $$;
revoke all on function public.set_meter_photo(uuid, meter_type, date, text) from public, anon;
grant execute on function public.set_meter_photo(uuid, meter_type, date, text) to authenticated;

notify pgrst, 'reload schema';
commit;
