-- Số đầu kỳ cho chỉ số điện/nước, sửa lập hóa đơn khi thiếu tháng liền trước,
-- bảng nhập chỉ số và thống kê tiêu thụ theo tháng.
-- Chạy sau release_finance.sql. An toàn khi chạy lại; không sửa chỉ số đã ghi.
--
-- Quy ước: số đầu của một kỳ = start_value nếu được nhập tay (phòng mới, thay
-- đồng hồ), nếu không thì = số cuối của lần ghi GẦN NHẤT trước kỳ đó (không bắt
-- buộc đúng tháng liền trước). Nhờ vậy số cuối tháng trước tự thành số đầu
-- tháng sau, và bỏ sót một tháng không còn chặn việc lập hóa đơn.
begin;
do $$ begin
  if to_regprocedure('public.guard_meter_reading()') is null
     or to_regprocedure('public.generate_invoice_for_period(uuid,date)') is null then
    raise exception 'MISSING_PREREQUISITE: cài release_finance.sql trước.';
  end if;
end $$;

alter table public.meter_readings add column if not exists start_value numeric(10,2);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'meter_readings_start_value_check') then
    alter table public.meter_readings add constraint meter_readings_start_value_check
      check (start_value is null or start_value >= 0);
  end if;
end $$;
comment on column public.meter_readings.start_value is
  'Số đầu kỳ nhập tay (phòng mới hoặc thay đồng hồ). NULL = lấy số cuối của lần ghi gần nhất trước kỳ.';
create index if not exists idx_meter_readings_room_type_period
  on public.meter_readings(room_id, meter_type, period_month desc);

-- Số cuối của lần ghi gần nhất trước kỳ.
create or replace function public.meter_previous_value(p_room_id uuid, p_type meter_type, p_period date)
returns numeric language sql stable security definer set search_path = public, pg_temp as $$
  select reading_value from public.meter_readings
   where room_id = p_room_id and meter_type = p_type and period_month < p_period
   order by period_month desc limit 1
$$;
revoke all on function public.meter_previous_value(uuid, meter_type, date) from public, anon, authenticated;

create or replace function public.guard_meter_reading()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_room uuid := case when tg_op = 'DELETE' then old.room_id else new.room_id end;
  v_period date := case when tg_op = 'DELETE' then old.period_month else new.period_month end;
  v_type meter_type := case when tg_op = 'DELETE' then old.meter_type else new.meter_type end;
  v_property uuid; v_prev numeric; v_start numeric; v_next record;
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
  -- Lần ghi kế tiếp lấy số đầu từ dòng này (trừ khi nó có số đầu riêng).
  select period_month, reading_value, start_value into v_next from public.meter_readings
   where room_id = v_room and meter_type = v_type and period_month > v_period
   order by period_month limit 1;
  if exists (select 1 from public.invoices where room_id = v_room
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

create or replace function public.generate_invoice_for_period(p_contract_id uuid,p_period date)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.contracts; r public.rooms; p public.properties; v_id uuid; v_end date;
  v_due date; v_next date; v_type meter_type; v_rate bigint; v_new numeric; v_old numeric; v_manual numeric;
  v_count int; v_water bigint; v_existing uuid;
begin
  if p_period is null or p_period<>date_trunc('month',p_period)::date or p_period>date_trunc('month',current_date)::date then
    raise exception 'Kỳ hóa đơn phải là ngày đầu tháng, không ở tương lai.';
  end if;
  select * into c from public.contracts where id=p_contract_id for update;
  if not found then raise exception 'Không tìm thấy hợp đồng.'; end if;
  select * into r from public.rooms where id=c.room_id for update;
  select * into p from public.properties where id=r.property_id;
  if auth.uid() is null or not public.is_property_manager_or_owner(p.id) or r.deleted_at is not null or p.deleted_at is not null then
    raise exception 'Bạn không có quyền lập hóa đơn.' using errcode='42501';
  end if;
  v_end := (p_period+interval '1 month - 1 day')::date;
  if c.start_date>v_end or (c.status='ended' and (c.ended_at is null or c.ended_at<p_period)) then
    raise exception 'Hợp đồng không có hiệu lực trong kỳ này.';
  end if;
  select id into v_existing from public.invoices where contract_id=c.id and period_month=p_period;
  if found then return jsonb_build_object('invoice_id',v_existing,'already_exists',true); end if;
  if c.monthly_rent<0 then raise exception 'Tiền thuê không được âm.'; end if;
  v_next := (p_period+interval '1 month')::date;
  v_due := v_next+(least(greatest(p.default_due_day,1),extract(day from (v_next+interval '1 month - 1 day'))::int)-1);
  insert into public.invoices(contract_id,room_id,period_month,issue_date,due_date,status)
    values(c.id,r.id,p_period,current_date,v_due,'draft') returning id into v_id;
  insert into public.invoice_items(invoice_id,item_type,description,quantity,unit_price)
    values(v_id,'rent','Tiền thuê phòng',1,c.monthly_rent);
  foreach v_type in array array['electricity'::meter_type,'water'::meter_type] loop
    if v_type='water' and p.water_billing_method<>'per_m3' then continue; end if;
    select unit_price into v_rate from public.property_rates where property_id=p.id and meter_type=v_type and effective_from<=p_period
      order by effective_from desc,created_at desc,id desc limit 1;
    if v_rate is null or v_rate<0 then raise exception 'Thiếu đơn giá % có hiệu lực đầu kỳ.',v_type; end if;
    v_new := null; v_manual := null;
    select reading_value,start_value into v_new,v_manual from public.meter_readings
      where room_id=r.id and meter_type=v_type and period_month=p_period;
    v_old := coalesce(v_manual, public.meter_previous_value(r.id,v_type,p_period));
    if v_new is null then raise exception 'Thiếu chỉ số % tháng này; chưa phát hành hóa đơn.',v_type; end if;
    if v_old is null then raise exception 'Thiếu chỉ số % đầu kỳ (chưa có lần ghi trước); nhập số đầu kỳ rồi lập lại.',v_type; end if;
    if v_new<0 or v_old<0 or v_new<v_old then raise exception 'Chỉ số % không hợp lệ: số mới phải lớn hơn hoặc bằng số cũ.',v_type; end if;
    insert into public.invoice_items(invoice_id,item_type,description,quantity,unit_price)
      values(v_id,v_type::text::invoice_item_type,
        format('%s (%s → %s)',case when v_type='electricity' then 'Tiền điện' else 'Tiền nước' end,v_old,v_new),v_new-v_old,v_rate);
  end loop;
  if p.water_billing_method='per_person' then
    select count(*) into v_count from public.contract_tenants ct join public.tenants t on t.id=ct.tenant_id
      where ct.contract_id=c.id and t.deleted_at is null
        and coalesce(ct.moved_in_at,c.start_date)<=v_end and (ct.moved_out_at is null or ct.moved_out_at>=p_period);
    if v_count=0 then raise exception 'Chưa có người thuê trong kỳ để tính nước theo đầu người.'; end if;
    v_water:=p.water_price_per_person;
    if v_water is null or v_water<0 then raise exception 'Chưa cài giá nước theo người hợp lệ.'; end if;
    insert into public.invoice_items(invoice_id,item_type,description,quantity,unit_price) values(v_id,'water','Tiền nước theo người',v_count,v_water);
  elsif p.water_billing_method='flat_per_room' then
    v_water:=p.water_flat_price;
    if v_water is null or v_water<0 then raise exception 'Chưa cài giá nước khoán hợp lệ.'; end if;
    insert into public.invoice_items(invoice_id,item_type,description,quantity,unit_price) values(v_id,'water','Tiền nước khoán/phòng',1,v_water);
  end if;
  if exists(select 1 from public.contract_services cs join public.property_services s on s.id=cs.service_id
    where cs.contract_id=c.id and (s.property_id<>p.id or cs.quantity<0 or s.unit_price<0)) then
    raise exception 'Dịch vụ sai nhà trọ hoặc có giá/số lượng âm.';
  end if;
  insert into public.invoice_items(invoice_id,item_type,description,quantity,unit_price)
    select v_id,'service',s.name,cs.quantity,s.unit_price from public.contract_services cs
    join public.property_services s on s.id=cs.service_id where cs.contract_id=c.id and s.is_active;
  update public.invoices set status=case when total=0 then 'paid'::invoice_status
    when due_date<current_date then 'overdue'::invoice_status else 'issued'::invoice_status end where id=v_id;
  return jsonb_build_object('invoice_id',v_id,'already_exists',false);
end $$;
revoke all on function public.generate_invoice_for_period(uuid,date) from public,anon;
grant execute on function public.generate_invoice_for_period(uuid,date) to authenticated;

-- Bảng nhập chỉ số của một kỳ: mọi phòng có hợp đồng hiệu lực trong kỳ (hoặc đã
-- có chỉ số kỳ này), kèm số cuối lần ghi trước để làm số đầu.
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
          'recorded_at', cur.recorded_at) order by t.mt)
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

-- Tiêu thụ điện/nước theo phòng và tháng (tối đa 24 tháng), kèm thành tiền theo
-- đơn giá có hiệu lực đầu mỗi kỳ.
create or replace function public.meter_usage_report(p_property_id uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not coalesce(public.is_property_member(p_property_id), false) then
    raise exception 'Bạn không có quyền xem thống kê.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_from > p_to
     or p_from <> date_trunc('month', p_from)::date or p_to <> date_trunc('month', p_to)::date
     or p_to > (p_from + interval '23 months')::date then
    raise exception 'Khoảng thống kê không hợp lệ (tối đa 24 tháng).';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'room_id', u.room_id, 'room_code', u.code, 'meter_type', u.meter_type,
      'period_month', u.period_month, 'start_value', u.start_value,
      'end_value', u.reading_value,
      'consumption', case when u.start_value is null then null else u.reading_value - u.start_value end,
      'unit_price', u.unit_price,
      'amount', case when u.start_value is null or u.unit_price is null then null
                     else round((u.reading_value - u.start_value) * u.unit_price) end
    ) order by u.period_month, u.code, u.meter_type)
    from (
      select m.room_id, r.code, m.meter_type, m.period_month, m.reading_value,
             coalesce(m.start_value, lag(m.reading_value) over w) as start_value,
             (select pr.unit_price from public.property_rates pr
               where pr.property_id = p_property_id and pr.meter_type = m.meter_type
                 and pr.effective_from <= m.period_month
               order by pr.effective_from desc, pr.created_at desc, pr.id desc limit 1) as unit_price
        from public.meter_readings m
        join public.rooms r on r.id = m.room_id
       where r.property_id = p_property_id and m.period_month <= p_to
      window w as (partition by m.room_id, m.meter_type order by m.period_month)
    ) u
    where u.period_month >= p_from
  ), '[]'::jsonb);
end $$;

-- Lịch sử chỉ số của người thuê dùng cùng quy ước số đầu kỳ.
create or replace function public.tenant_portal_meter_history(p_contract_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare
  v_room_id uuid;
  v_start_date date;
  v_show_billing boolean;
begin
  if auth.uid() is null or not public.tenant_can_access(p_contract_id) then
    raise exception 'Bạn không có quyền truy cập phòng này.' using errcode='42501';
  end if;
  select r.id,c.start_date,p.tenant_portal_show_billing
    into v_room_id,v_start_date,v_show_billing
  from public.contracts c
  join public.rooms r on r.id=c.room_id
  join public.properties p on p.id=r.property_id
  where c.id=p_contract_id;
  if not coalesce(v_show_billing,false) then
    return '[]'::jsonb;
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'meter_type',x.meter_type,
      'period_month',x.period_month,
      'reading_value',x.reading_value,
      'previous_value',x.previous_value,
      'consumption',case when x.previous_value is null then null else x.reading_value-x.previous_value end
    ) order by x.period_month desc,x.meter_type),'[]'::jsonb)
    from (
      select y.*, row_number() over (partition by y.meter_type order by y.period_month desc) as period_rank
      from (
        select meter_type, period_month, reading_value,
          coalesce(start_value, lag(reading_value) over (partition by meter_type order by period_month)) as previous_value
        from public.meter_readings
        where room_id=v_room_id
      ) y
      where y.period_month>=date_trunc('month',v_start_date)::date
    ) x
    where x.period_rank<=12
  );
end $$;

revoke all on function public.meter_entry_sheet(uuid, date) from public, anon;
revoke all on function public.meter_usage_report(uuid, date, date) from public, anon;
revoke all on function public.tenant_portal_meter_history(uuid) from public, anon;
grant execute on function public.meter_entry_sheet(uuid, date) to authenticated;
grant execute on function public.meter_usage_report(uuid, date, date) to authenticated;
grant execute on function public.tenant_portal_meter_history(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
