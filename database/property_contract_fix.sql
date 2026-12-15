begin;

-- One transaction for both choices in the contract form. The request UUID is
-- also the contract ID, so retrying after a lost response can return that row.
create or replace function public.management_create_contract(
  p_request_id uuid, p_property_id uuid, p_room_id uuid, p_tenant_id uuid,
  p_full_name text, p_phone text, p_start_date date, p_end_date date,
  p_monthly_rent bigint, p_deposit_amount bigint, p_billing_day integer
) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare
  v_room public.rooms;
  v_tenant_id uuid;
  v_previous_room uuid;
begin
  if auth.uid() is null or not public.is_property_manager_or_owner(p_property_id) then
    raise exception 'Bạn không có quyền tạo hợp đồng ở nhà trọ này.' using errcode='42501';
  end if;

  select r.* into v_room from public.rooms r join public.properties p on p.id=r.property_id
  where r.id=p_room_id and r.property_id=p_property_id and r.deleted_at is null and p.deleted_at is null
  for update of r;
  if not found then raise exception 'Phòng không thuộc nhà trọ đang chọn hoặc đã bị xóa.'; end if;

  if p_request_id is null or p_start_date is null or p_end_date<p_start_date
    or p_monthly_rent is null or p_monthly_rent<0 or p_deposit_amount is null or p_deposit_amount<0
    or (p_billing_day is not null and p_billing_day not between 1 and 31) then
    raise exception 'Thông tin hợp đồng không hợp lệ.';
  end if;

  select room_id into v_previous_room from public.contracts where id=p_request_id;
  if found then
    if v_previous_room=p_room_id then return p_request_id; end if;
    raise exception 'Mã hợp đồng đã được sử dụng. Hãy mở lại biểu mẫu.';
  end if;

  if exists(select 1 from public.contracts where room_id=p_room_id and status='active') then
    raise exception 'Phòng này đã có hợp đồng còn hiệu lực.';
  end if;
  if v_room.status<>'available' then raise exception 'Phòng này hiện chưa sẵn sàng cho thuê.'; end if;

  if p_tenant_id is null then
    if nullif(btrim(p_full_name),'') is null then raise exception 'Vui lòng nhập họ tên người thuê.'; end if;
    select t.id into v_tenant_id from public.management_create_tenant(
      p_property_id, btrim(p_full_name), nullif(btrim(p_phone),''), null, null, null
    ) t;
  else
    select t.id into v_tenant_id from public.tenants t
    join public.tenant_property_links l on l.tenant_id=t.id
    where t.id=p_tenant_id and t.deleted_at is null and l.property_id=p_property_id
    for share of t;
    if not found then raise exception 'Người thuê không thuộc nhà trọ đang chọn hoặc đã bị xóa.'; end if;
  end if;

  insert into public.contracts(id,room_id,start_date,end_date,monthly_rent,deposit_amount,billing_day,status)
  values(p_request_id,p_room_id,p_start_date,p_end_date,p_monthly_rent,p_deposit_amount,p_billing_day,'active');
  insert into public.contract_tenants(contract_id,tenant_id,is_representative,moved_in_at)
  values(p_request_id,v_tenant_id,true,p_start_date);
  return p_request_id;
end $$;

-- Keep the previous client entry point working with the same property checks.
create or replace function public.create_contract_with_tenant(
  p_room_id uuid,p_tenant_id uuid,p_start_date date,p_end_date date,
  p_monthly_rent bigint,p_deposit_amount bigint,p_billing_day int
) returns uuid language sql security definer set search_path=public,pg_temp as $$
  select public.management_create_contract(gen_random_uuid(),public.get_room_property(p_room_id),
    p_room_id,p_tenant_id,null,null,p_start_date,p_end_date,p_monthly_rent,p_deposit_amount,p_billing_day);
$$;

-- Direct writes that add occupants must honor the same registry as the form.
create or replace function public.management_check_contract_tenant()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if auth.uid() is null then return new; end if;
  if tg_op='UPDATE' then
    if new.contract_id=old.contract_id and new.tenant_id=old.tenant_id then return new; end if;
  end if;
  if not exists(
    select 1 from public.contracts c join public.rooms r on r.id=c.room_id
    join public.tenant_property_links l on l.property_id=r.property_id
    join public.tenants t on t.id=l.tenant_id
    where c.id=new.contract_id and t.id=new.tenant_id and t.deleted_at is null
  ) then
    raise exception 'Người thuê không thuộc nhà trọ của hợp đồng hoặc đã bị xóa.';
  end if;
  return new;
end $$;
drop trigger if exists management_check_tenant on public.contract_tenants;
create trigger management_check_tenant before insert or update on public.contract_tenants
for each row execute function public.management_check_contract_tenant();
revoke all on function public.management_check_contract_tenant() from public,anon,authenticated;

revoke all on function public.management_create_contract(uuid,uuid,uuid,uuid,text,text,date,date,bigint,bigint,integer),
  public.create_contract_with_tenant(uuid,uuid,date,date,bigint,bigint,integer) from public,anon;
grant execute on function public.management_create_contract(uuid,uuid,uuid,uuid,text,text,date,date,bigint,bigint,integer),
  public.create_contract_with_tenant(uuid,uuid,date,date,bigint,bigint,integer) to authenticated;

notify pgrst,'reload schema';
commit;
