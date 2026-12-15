-- Release hardening. Apply after all feature scripts; safe to repeat.
-- A prior balance is informational: each receivable lives on its ORIGINAL invoice.
begin;

-- Never silently redistribute historical money when upgrading a live database.
do $$ begin
  if exists (select 1 from public.invoices where status <> 'void' and paid_amount > subtotal) then
    raise exception 'RECONCILIATION_REQUIRED: Có hóa đơn đã thu vượt tiền kỳ này. Sao lưu và phân bổ lại khoản thu về hóa đơn gốc trước khi nâng cấp; không tự xóa hoặc sửa khoản thu.';
  end if;
end $$;

create or replace function public.set_invoice_previous_balance()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  select coalesce(sum(greatest(subtotal - paid_amount, 0)), 0)
    into new.previous_balance from public.invoices
    where contract_id = new.contract_id and period_month < new.period_month
      and status in ('issued','partially_paid','overdue');
  new.total := coalesce(new.subtotal, 0);
  return new;
end $$;
drop trigger if exists trg_invoices_set_previous_balance on public.invoices;
create trigger trg_invoices_set_previous_balance before insert on public.invoices
for each row execute function public.set_invoice_previous_balance();

create or replace function public.recalc_invoice_subtotal()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid := coalesce(new.invoice_id, old.invoice_id); v_sum bigint;
begin
  perform 1 from public.invoices where id = v_id for update;
  select coalesce(sum(amount),0) into v_sum from public.invoice_items where invoice_id = v_id;
  if exists (select 1 from public.invoices where id = v_id and paid_amount > v_sum) then
    raise exception 'Không được giảm hóa đơn xuống dưới số tiền đã thu.';
  end if;
  update public.invoices set subtotal = v_sum, total = v_sum,
    status = case when status in ('draft','void') then status
      when paid_amount >= v_sum then 'paid'::invoice_status
      when paid_amount > 0 then 'partially_paid'::invoice_status
      when due_date < current_date then 'overdue'::invoice_status
      else 'issued'::invoice_status end where id = v_id;
  return coalesce(new,old);
end $$;

create or replace function public.recalc_invoice_after_payment()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id uuid := coalesce(new.invoice_id,old.invoice_id); v_paid bigint;
begin
  if v_id is null then return coalesce(new,old); end if;
  perform 1 from public.invoices where id = v_id for update;
  select coalesce(sum(amount),0) into v_paid from public.payments where invoice_id=v_id and kind='invoice';
  update public.invoices set paid_amount=v_paid,
    status=case when v_paid>=total then 'paid'::invoice_status
      when v_paid>0 then 'partially_paid'::invoice_status
      when due_date<current_date then 'overdue'::invoice_status
      else 'issued'::invoice_status end
    where id=v_id and status not in ('draft','void');
  return coalesce(new,old);
end $$;

create or replace function public.recalc_deposit_status_after_payment()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid := coalesce(new.contract_id,old.contract_id); v_amount bigint; v_refunded bigint;
begin
  select deposit_amount into v_amount from public.contracts where id=v_id for update;
  select coalesce(sum(amount),0) into v_refunded from public.payments where contract_id=v_id and kind='deposit_refund';
  update public.contracts set deposit_status=case when v_refunded<=0 then 'held'::deposit_status
    when v_refunded>=v_amount then 'refunded'::deposit_status else 'partially_refunded'::deposit_status end where id=v_id;
  return coalesce(new,old);
end $$;

-- Serialize concurrent payments/refunds, also for requests sent outside the UI.
create or replace function public.guard_financial_payment()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.contracts; i public.invoices; v_sum bigint; v_id uuid;
begin
  v_id := case when tg_op='DELETE' then old.contract_id else new.contract_id end;
  select * into c from public.contracts where id=v_id for update;
  if not found then raise exception 'Không tìm thấy hợp đồng.'; end if;
  if auth.uid() is null or not public.is_property_member(public.get_contract_property(v_id)) then
    raise exception 'Bạn không có quyền ghi nhận khoản thu.' using errcode='42501';
  end if;
  if tg_op='UPDATE' and (new.id<>old.id or new.contract_id<>old.contract_id or new.invoice_id is distinct from old.invoice_id or new.kind<>old.kind) then
    raise exception 'Không được chuyển khoản thu sang hợp đồng hoặc hóa đơn khác.';
  end if;
  if tg_op='DELETE' then return old; end if;
  new.recorded_by := auth.uid();
  if new.kind='invoice' then
    select * into i from public.invoices where id=new.invoice_id for update;
    if not found or i.contract_id<>new.contract_id or i.status in ('draft','void') then
      raise exception 'Hóa đơn không hợp lệ hoặc không thuộc hợp đồng này.';
    end if;
    select coalesce(sum(amount),0) into v_sum from public.payments
      where invoice_id=i.id and kind='invoice' and id<>new.id;
    if new.amount<=0 or new.amount+v_sum>i.total then
      raise exception 'Số tiền vượt quá số dư hóa đơn. Hãy tải lại trước khi thu.';
    end if;
  elsif new.kind='deposit_refund' then
    if not public.is_property_manager_or_owner(public.get_contract_property(v_id)) then
      raise exception 'Chỉ chủ trọ hoặc quản lý được hoàn cọc.' using errcode='42501';
    end if;
    if new.invoice_id is not null then raise exception 'Hoàn cọc không gắn với hóa đơn.'; end if;
    select coalesce(sum(amount),0) into v_sum from public.payments
      where contract_id=v_id and kind='deposit_refund' and id<>new.id;
    if new.amount<=0 or new.amount+v_sum>c.deposit_amount then
      raise exception 'Số tiền hoàn vượt quá số cọc còn giữ.';
    end if;
  elsif new.invoice_id is not null then
    raise exception 'Chỉ khoản thanh toán hóa đơn được gắn invoice_id.';
  end if;
  return new;
end $$;
drop trigger if exists trg_payments_guard_finance on public.payments;
create trigger trg_payments_guard_finance before insert or update or delete on public.payments
for each row execute function public.guard_financial_payment();

-- Durable history survives deletion; clients cannot forge or erase this history.
create or replace function public.audit_financial_change()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_row jsonb := case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end; v_property uuid;
begin
  if tg_table_name='invoices' then
    v_property := public.get_room_property((v_row->>'room_id')::uuid);
  else
    v_property := public.get_contract_property((v_row->>'contract_id')::uuid);
  end if;
  insert into public.audit_logs(property_id,user_id,table_name,record_id,action,old_data,new_data)
  values(v_property,auth.uid(),tg_table_name,(v_row->>'id')::uuid,lower(tg_op)::audit_action,
    case when tg_op<>'INSERT' then to_jsonb(old) end,
    case when tg_op<>'DELETE' then to_jsonb(new) end);
  return coalesce(new,old);
end $$;
drop trigger if exists trg_payments_audit_release on public.payments;
create trigger trg_payments_audit_release after insert or update or delete on public.payments
for each row execute function public.audit_financial_change();
drop trigger if exists trg_invoices_audit_release on public.invoices;
create trigger trg_invoices_audit_release after insert or update or delete on public.invoices
for each row execute function public.audit_financial_change();
revoke insert,update,delete,truncate on public.audit_logs from anon,authenticated;

-- Repair duplicated balances without moving/deleting any historical payment.
update public.invoices set total=subtotal,
  status=case when status in ('draft','void') then status
    when paid_amount>=subtotal then 'paid'::invoice_status
    when paid_amount>0 then 'partially_paid'::invoice_status
    when due_date<current_date then 'overdue'::invoice_status
    else 'issued'::invoice_status end
where total<>subtotal or (status not in ('draft','void') and paid_amount>=subtotal and status<>'paid');

update public.invoices i set previous_balance=(
  select coalesce(sum(greatest(j.subtotal-j.paid_amount,0)),0) from public.invoices j
  where j.contract_id=i.contract_id and j.period_month<i.period_month and j.status in ('issued','partially_paid','overdue'))
where previous_balance<>0;

create or replace function public.generate_invoice_for_period(p_contract_id uuid,p_period date)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare c public.contracts; r public.rooms; p public.properties; v_id uuid; v_end date;
  v_due date; v_next date; v_type meter_type; v_rate bigint; v_new numeric; v_old numeric;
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
  -- end_date is an expiry reminder; ended_at alone records actual termination.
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
    select reading_value into v_new from public.meter_readings where room_id=r.id and meter_type=v_type and period_month=p_period;
    select reading_value into v_old from public.meter_readings where room_id=r.id and meter_type=v_type and period_month=(p_period-interval '1 month')::date;
    if v_new is null or v_old is null then raise exception 'Thiếu chỉ số % tháng này hoặc tháng trước; chưa phát hành hóa đơn.',v_type; end if;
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
revoke all on function public.guard_financial_payment(),public.audit_financial_change(),public.recalc_invoice_after_payment(),public.recalc_invoice_subtotal(),public.recalc_deposit_status_after_payment() from public,anon,authenticated;

-- Atomic creation avoids properties/contracts with missing membership/occupants.
create or replace function public.create_property_with_owner(p_name text,p_address text,p_billing_day int,p_due_day int)
returns public.properties language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.properties;
begin
  if auth.uid() is null or exists(select 1 from auth.users where id=auth.uid() and raw_app_meta_data->>'tenant_account'='true') then
    raise exception 'Chỉ tài khoản chủ trọ được tạo nhà.' using errcode='42501';
  end if;
  if nullif(trim(p_name),'') is null or p_billing_day not between 1 and 31 or p_due_day not between 1 and 31 then raise exception 'Tên hoặc ngày tính tiền không hợp lệ.'; end if;
  insert into public.properties(name,address,owner_id,default_billing_day,default_due_day)
    values(trim(p_name),nullif(trim(p_address),''),auth.uid(),p_billing_day,p_due_day) returning * into p;
  insert into public.property_members(property_id,user_id,role) values(p.id,auth.uid(),'owner');
  return p;
end $$;
create or replace function public.create_contract_with_tenant(p_room_id uuid,p_tenant_id uuid,p_start_date date,p_end_date date,p_monthly_rent bigint,p_deposit_amount bigint,p_billing_day int)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare r public.rooms; v_id uuid;
begin
  select * into r from public.rooms where id=p_room_id for update;
  if not found or r.deleted_at is not null or not public.is_property_manager_or_owner(r.property_id) or auth.uid() is null then
    raise exception 'Bạn không có quyền tạo hợp đồng.' using errcode='42501';
  end if;
  if not exists(select 1 from public.tenants t join public.properties p on p.id=r.property_id where t.id=p_tenant_id and t.owner_id=p.owner_id and t.deleted_at is null) then
    raise exception 'Người thuê không thuộc chủ nhà hoặc đã bị xóa.';
  end if;
  if p_start_date is null or p_monthly_rent is null or p_deposit_amount is null or p_monthly_rent<0 or p_deposit_amount<0 or p_end_date<p_start_date or (p_billing_day is not null and p_billing_day not between 1 and 31) then raise exception 'Thông tin hợp đồng không hợp lệ.'; end if;
  insert into public.contracts(room_id,start_date,end_date,monthly_rent,deposit_amount,billing_day,status)
    values(r.id,p_start_date,p_end_date,p_monthly_rent,p_deposit_amount,p_billing_day,'active') returning id into v_id;
  insert into public.contract_tenants(contract_id,tenant_id,is_representative,moved_in_at) values(v_id,p_tenant_id,true,p_start_date);
  return v_id;
end $$;
revoke all on function public.create_property_with_owner(text,text,int,int),public.create_contract_with_tenant(uuid,uuid,date,date,bigint,bigint,int) from public,anon;
grant execute on function public.create_property_with_owner(text,text,int,int),public.create_contract_with_tenant(uuid,uuid,date,date,bigint,bigint,int) to authenticated;

comment on column public.invoices.previous_balance is 'Snapshot for reference only; pay each original invoice separately. Never add to total.';
comment on column public.invoices.total is 'Current-period charges only; equals subtotal. Historical debt remains on original invoices.';
-- Retrying the same payment request must return its original receipt.
alter table public.payments add column if not exists request_id uuid;
create unique index if not exists payments_request_identity on public.payments(contract_id,request_id) where request_id is not null;
create or replace function public.record_payment_once(p_request_id uuid,p_contract_id uuid,p_invoice_id uuid,
  p_kind payment_kind,p_amount bigint,p_method payment_method,p_paid_at timestamptz,p_reference text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid; existing public.payments;
begin
  if p_request_id is null or p_contract_id is null or p_amount is null or p_amount<=0 or p_paid_at is null or p_kind is null or p_method is null then
    raise exception 'Thông tin khoản thu không hợp lệ.';
  end if;
  perform 1 from public.contracts where id=p_contract_id for update;
  if not found or auth.uid() is null or not public.is_property_member(public.get_contract_property(p_contract_id)) then
    raise exception 'Bạn không có quyền ghi nhận khoản thu.' using errcode='42501';
  end if;
  select * into existing from public.payments where contract_id=p_contract_id and request_id=p_request_id;
  if found then
    if existing.invoice_id is distinct from p_invoice_id or existing.kind<>p_kind or existing.amount<>p_amount
      or existing.method<>p_method or existing.paid_at<>p_paid_at or existing.reference is distinct from p_reference
      or existing.recorded_by is distinct from auth.uid() then
      raise exception 'Mã giao dịch đã được sử dụng với nội dung khác. Tải lại và kiểm tra lịch sử thu.';
    end if;
    return existing.id;
  end if;
  insert into public.payments(contract_id,invoice_id,kind,amount,method,paid_at,reference,recorded_by,request_id)
    values(p_contract_id,p_invoice_id,p_kind,p_amount,p_method,p_paid_at,p_reference,auth.uid(),p_request_id) returning id into v_id;
  return v_id;
end $$;
revoke all on function public.record_payment_once(uuid,uuid,uuid,payment_kind,bigint,payment_method,timestamptz,text) from public,anon;
grant execute on function public.record_payment_once(uuid,uuid,uuid,payment_kind,bigint,payment_method,timestamptz,text) to authenticated;

-- Freeze issued meter evidence and validate at the database boundary.
create or replace function public.guard_meter_reading()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_room uuid := case when tg_op='DELETE' then old.room_id else new.room_id end;
  v_period date := case when tg_op='DELETE' then old.period_month else new.period_month end;
  v_property uuid; v_prev numeric; v_next numeric;
begin
  select property_id into v_property from public.rooms where id=v_room for update;
  if auth.uid() is null or not public.is_property_member(v_property) then
    raise exception 'Bạn không có quyền ghi chỉ số.' using errcode='42501';
  end if;
  if tg_op='UPDATE' and (new.room_id<>old.room_id or new.meter_type<>old.meter_type or new.period_month<>old.period_month) then
    raise exception 'Không được chuyển chỉ số sang phòng hoặc kỳ khác.';
  end if;
  if tg_op='UPDATE' and new.reading_value=old.reading_value then return new; end if;
  if exists(select 1 from public.invoices where room_id=v_room
    and period_month in (v_period,(v_period+interval '1 month')::date) and status not in ('draft','void')) then
    raise exception 'Chỉ số đã dùng trong hóa đơn phát hành. Đối soát hóa đơn trước khi sửa hoặc xóa.';
  end if;
  if tg_op='DELETE' then return old; end if;
  if new.reading_value<0 or new.reading_value='NaN'::numeric then raise exception 'Chỉ số phải là số không âm.'; end if;
  select reading_value into v_prev from public.meter_readings where room_id=v_room and meter_type=new.meter_type
    and period_month<v_period order by period_month desc limit 1;
  select reading_value into v_next from public.meter_readings where room_id=v_room and meter_type=new.meter_type
    and period_month>v_period order by period_month limit 1;
  if new.reading_value<v_prev or new.reading_value>v_next then
    raise exception 'Chỉ số không khớp thứ tự tháng trước/tháng sau. Kiểm tra lại đồng hồ.';
  end if;
  new.recorded_by:=auth.uid();
  return new;
end $$;
drop trigger if exists trg_meter_guard_release on public.meter_readings;
create trigger trg_meter_guard_release before insert or update or delete on public.meter_readings
for each row execute function public.guard_meter_reading();
revoke all on function public.guard_meter_reading() from public,anon,authenticated;

-- Legacy direct API edits must preserve invoice identity and money consistency.
create or replace function public.guard_invoice_item_identity()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
  if tg_op='UPDATE' and new.invoice_id<>old.invoice_id then raise exception 'Không được chuyển dòng phí sang hóa đơn khác.'; end if;
  if new.quantity<0 or new.quantity='NaN'::numeric or new.unit_price<0 then raise exception 'Số lượng và đơn giá phải không âm.'; end if;
  return new;
end $$;
drop trigger if exists trg_invoice_items_guard_release on public.invoice_items;
create trigger trg_invoice_items_guard_release before insert or update on public.invoice_items
for each row execute function public.guard_invoice_item_identity();

create or replace function public.guard_invoice_identity()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
  if tg_op='UPDATE' and (new.room_id<>old.room_id or new.contract_id<>old.contract_id or new.period_month<>old.period_month) then
    raise exception 'Không được chuyển hóa đơn sang hợp đồng, phòng hoặc kỳ khác.';
  end if;
  if not exists(select 1 from public.contracts where id=new.contract_id and room_id=new.room_id) then raise exception 'Phòng không thuộc hợp đồng hóa đơn.'; end if;
  if new.total<>new.subtotal or new.subtotal<0 or new.paid_amount<0 or new.paid_amount>new.total then
    raise exception 'Tổng hóa đơn hoặc số tiền đã thu không hợp lệ.';
  end if;
  return new;
end $$;
drop trigger if exists trg_invoice_identity_release on public.invoices;
create trigger trg_invoice_identity_release before insert or update on public.invoices
for each row execute function public.guard_invoice_identity();

-- Aggregate inside PostgreSQL, avoiding REST row limits and huge URL IN lists.
create or replace function public.billing_financial_summary(p_property_id uuid,p_periods jsonb)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_debt bigint; v_series jsonb;
begin
  if auth.uid() is null or not public.is_property_member(p_property_id) then
    raise exception 'Bạn không có quyền xem báo cáo.' using errcode='42501';
  end if;
  if jsonb_typeof(p_periods)<>'array' or jsonb_array_length(p_periods) not between 1 and 24 then
    raise exception 'Danh sách kỳ báo cáo không hợp lệ.';
  end if;
  if exists(select 1 from jsonb_array_elements(p_periods) x where (x->>'start')::timestamptz is null
    or (x->>'end')::timestamptz is null or (x->>'end')::timestamptz<=(x->>'start')::timestamptz
    or (x->>'end')::timestamptz>(x->>'start')::timestamptz+interval '32 days') then raise exception 'Khoảng thời gian báo cáo không hợp lệ.'; end if;
  select coalesce(sum(greatest(i.total-i.paid_amount,0)),0) into v_debt
    from public.invoices i join public.rooms r on r.id=i.room_id where r.property_id=p_property_id
    and i.status in ('issued','partially_paid','overdue');
  select jsonb_agg(jsonb_build_object('month',x->>'month','amount',(
    select coalesce(sum(pay.amount),0) from public.payments pay join public.invoices i on i.id=pay.invoice_id
    join public.rooms r on r.id=i.room_id where r.property_id=p_property_id and pay.kind='invoice'
      and pay.paid_at>=(x->>'start')::timestamptz and pay.paid_at<(x->>'end')::timestamptz
  )) order by n) into v_series from jsonb_array_elements(p_periods) with ordinality a(x,n);
  return jsonb_build_object('outstanding_debt',v_debt,'series',v_series);
end $$;
revoke all on function public.billing_financial_summary(uuid,jsonb) from public,anon;
grant execute on function public.billing_financial_summary(uuid,jsonb) to authenticated;

-- Price date is explicit, and all water/electricity settings save together.
create or replace function public.save_billing_settings(p_property_id uuid,p_water_method water_billing_method,
  p_water_per_person bigint,p_water_flat bigint,p_effective_from date,p_electricity_price bigint,p_water_price bigint)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
  perform 1 from public.properties where id=p_property_id and deleted_at is null for update;
  if not found or auth.uid() is null or not public.is_property_manager_or_owner(p_property_id) then
    raise exception 'Bạn không có quyền thay đổi giá.' using errcode='42501';
  end if;
  if p_water_method is null or p_effective_from is null or p_effective_from<>date_trunc('month',p_effective_from)::date
    or p_water_per_person<0 or p_water_flat<0 or p_electricity_price<0 or p_water_price<0
    or (p_water_method='per_person' and p_water_per_person is null)
    or (p_water_method='flat_per_room' and p_water_flat is null) then
    raise exception 'Giá phải không âm, đủ cấu hình và ngày áp dụng phải là đầu tháng.';
  end if;
  update public.properties set water_billing_method=p_water_method,water_price_per_person=p_water_per_person,water_flat_price=p_water_flat where id=p_property_id;
  if p_electricity_price is not null then
    insert into public.property_rates(property_id,meter_type,unit_price,effective_from,created_at)
      values(p_property_id,'electricity',p_electricity_price,p_effective_from,clock_timestamp());
  end if;
  if p_water_price is not null then
    insert into public.property_rates(property_id,meter_type,unit_price,effective_from,created_at)
      values(p_property_id,'water',p_water_price,p_effective_from,clock_timestamp());
  end if;
end $$;
revoke all on function public.save_billing_settings(uuid,water_billing_method,bigint,bigint,date,bigint,bigint) from public,anon;
grant execute on function public.save_billing_settings(uuid,water_billing_method,bigint,bigint,date,bigint,bigint) to authenticated;

notify pgrst,'reload schema';
commit;
