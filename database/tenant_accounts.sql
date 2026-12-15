-- Run LAST, after tenant_portal_extras.sql, debt_notifications.sql and tenant_requests_v2.sql.
begin;

create or replace function public.normalize_tenant_phone(p_phone text)
returns text language sql immutable set search_path=public as $$
  select case when regexp_replace(trim(p_phone),'[ ()+.-]','','g') ~ '^0[35789][0-9]{8}$'
    then '84'||substr(regexp_replace(trim(p_phone),'[ ()+.-]','','g'),2)
    when regexp_replace(trim(p_phone),'[ ()+.-]','','g') ~ '^84[35789][0-9]{8}$'
    then regexp_replace(trim(p_phone),'[ ()+.-]','','g') else null end
$$;

create table if not exists public.tenant_login_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  phone text not null unique,
  created_at timestamptz not null default now()
);
create table if not exists public.tenant_login_grants (
  user_id uuid not null references public.tenant_login_accounts(user_id) on delete cascade,
  contract_id uuid not null references public.contracts(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  revoked boolean not null default false,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  primary key(user_id,contract_id,tenant_id)
);
alter table public.tenant_login_accounts enable row level security;
alter table public.tenant_login_grants enable row level security;
revoke all on public.tenant_login_accounts, public.tenant_login_grants from anon, authenticated;
grant all on public.tenant_login_accounts, public.tenant_login_grants to service_role;

-- Never infer ownership from a phone supplied by the browser.
create or replace function public.tenant_has_contract(p_user_id uuid,p_contract_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from tenant_login_grants g
    join contracts c on c.id=g.contract_id join rooms r on r.id=c.room_id
    join properties p on p.id=r.property_id join tenants t on t.id=g.tenant_id
    join contract_tenants ct on ct.contract_id=g.contract_id and ct.tenant_id=g.tenant_id
    where g.user_id=p_user_id and g.contract_id=p_contract_id and not g.revoked
      and c.status='active' and t.deleted_at is null and r.deleted_at is null and p.deleted_at is null
      and ct.moved_out_at is null and (ct.moved_in_at is null or ct.moved_in_at<=current_date))
$$;
revoke all on function public.tenant_has_contract(uuid,uuid) from public,anon,authenticated;
create or replace function public.tenant_can_access(p_contract_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select public.tenant_has_contract(auth.uid(),p_contract_id)
$$;
revoke all on function public.tenant_can_access(uuid) from public,anon;
grant execute on function public.tenant_can_access(uuid) to authenticated;

create or replace function public.tenant_my_contracts()
returns jsonb language sql stable security definer set search_path=public as $$
 select coalesce(jsonb_agg(x order by x->>'property_name',x->>'room_code'),'[]') from (
  select distinct on(c.id) jsonb_build_object('contract_id',c.id,'property_name',p.name,
    'room_code',r.code,'phone',t.phone) x
  from tenant_login_grants g join contracts c on c.id=g.contract_id
  join rooms r on r.id=c.room_id join properties p on p.id=r.property_id
  join tenants t on t.id=g.tenant_id
  where g.user_id=auth.uid() and not g.revoked and public.tenant_can_access(c.id)
    and exists(select 1 from contract_tenants ct where ct.contract_id=c.id and ct.tenant_id=g.tenant_id
      and ct.moved_out_at is null and (ct.moved_in_at is null or ct.moved_in_at<=current_date))
  order by c.id,g.created_at,g.tenant_id
 ) q
$$;
revoke all on function public.tenant_my_contracts() from public,anon;
grant execute on function public.tenant_my_contracts() to authenticated;

-- Caller-scoped validation; returns no password or unrelated account details.
create or replace function public.tenant_account_target(p_contract_id uuid,p_tenant_id uuid,p_reset boolean default false)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_phone text; v_user uuid; v_name text;
begin
 if not coalesce(is_property_manager_or_owner(get_contract_property(p_contract_id)),false) then
   raise exception 'Bạn không có quyền cấp tài khoản cho hợp đồng này.'; end if;
 select normalize_tenant_phone(t.phone),t.full_name into v_phone,v_name
 from contract_tenants ct join tenants t on t.id=ct.tenant_id
 join contracts c on c.id=ct.contract_id join rooms r on r.id=c.room_id join properties p on p.id=r.property_id
 where ct.contract_id=p_contract_id and ct.tenant_id=p_tenant_id and c.status='active'
   and ct.moved_out_at is null and (ct.moved_in_at is null or ct.moved_in_at<=current_date)
   and t.deleted_at is null and r.deleted_at is null and p.deleted_at is null;
 if v_phone is null then raise exception 'Người thuê cần có SĐT di động Việt Nam hợp lệ và đang ở trong hợp đồng.'; end if;
 select user_id into v_user from tenant_login_accounts where phone=v_phone;
 if p_reset and (v_user is null or not exists(select 1 from tenant_login_grants
     where user_id=v_user and contract_id=p_contract_id and tenant_id=p_tenant_id and not revoked)
   or exists(select 1 from tenant_login_grants g where g.user_id=v_user and not g.revoked
     and not is_property_manager_or_owner(get_contract_property(g.contract_id)))) then
   raise exception 'Không thể đặt lại mật khẩu: tài khoản chưa được cấp hoặc đang dùng tại nhà trọ của chủ khác.';
 end if;
 return jsonb_build_object('phone',v_phone,'user_id',v_user,'full_name',v_name);
end $$;
revoke all on function public.tenant_account_target(uuid,uuid,boolean) from public,anon;
grant execute on function public.tenant_account_target(uuid,uuid,boolean) to authenticated;

-- Only the provisioning Edge Function may bind an Auth identity.
create or replace function public.tenant_account_bind(p_actor uuid,p_contract_id uuid,p_tenant_id uuid,p_user_id uuid,p_phone text)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from property_members where property_id=get_contract_property(p_contract_id)
     and user_id=p_actor and role in ('owner','manager')) then raise exception 'Không có quyền cấp tài khoản.'; end if;
 if not exists(select 1 from auth.users where id=p_user_id and phone=p_phone
     and raw_app_meta_data->>'tenant_account'='true') then raise exception 'Tài khoản không hợp lệ.'; end if;
 if not exists(select 1 from contract_tenants ct join tenants t on t.id=ct.tenant_id
   join contracts c on c.id=ct.contract_id join rooms r on r.id=c.room_id join properties p on p.id=r.property_id
   where ct.contract_id=p_contract_id and ct.tenant_id=p_tenant_id and normalize_tenant_phone(t.phone)=p_phone
    and c.status='active' and ct.moved_out_at is null and (ct.moved_in_at is null or ct.moved_in_at<=current_date)
    and t.deleted_at is null and r.deleted_at is null and p.deleted_at is null) then raise exception 'Hợp đồng hoặc SĐT đã thay đổi. Hãy tải lại.'; end if;
 insert into tenant_login_accounts(user_id,phone) values(p_user_id,p_phone) on conflict(user_id) do nothing;
 if not exists(select 1 from tenant_login_accounts where user_id=p_user_id and phone=p_phone) then raise exception 'SĐT không khớp tài khoản.'; end if;
 insert into tenant_login_grants(user_id,contract_id,tenant_id,created_by) values(p_user_id,p_contract_id,p_tenant_id,p_actor)
 on conflict(user_id,contract_id,tenant_id) do update set revoked=false,created_by=p_actor;
end $$;
revoke all on function public.tenant_account_bind(uuid,uuid,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.tenant_account_bind(uuid,uuid,uuid,uuid,text) to service_role;

create or replace function public.tenant_account_revoke(p_contract_id uuid,p_tenant_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not coalesce(is_property_manager_or_owner(get_contract_property(p_contract_id)),false) then raise exception 'Không có quyền thu hồi tài khoản.'; end if;
 update tenant_login_grants set revoked=true where contract_id=p_contract_id and tenant_id=p_tenant_id;
 delete from push_subscriptions where contract_id=p_contract_id and tenant_user_id in (
   select user_id from tenant_login_grants where contract_id=p_contract_id and tenant_id=p_tenant_id);
end $$;
revoke all on function public.tenant_account_revoke(uuid,uuid) from public,anon;
grant execute on function public.tenant_account_revoke(uuid,uuid) to authenticated;

create or replace function public.tenant_accounts_for_contract(p_contract_id uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
begin
 if not coalesce(is_property_manager_or_owner(get_contract_property(p_contract_id)),false) then raise exception 'Không có quyền xem tài khoản.'; end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('tenant_id',g.tenant_id,'phone',a.phone,'revoked',g.revoked)),'[]')
   from tenant_login_grants g join tenant_login_accounts a on a.user_id=g.user_id where g.contract_id=p_contract_id);
end $$;
revoke all on function public.tenant_accounts_for_contract(uuid) from public,anon;
grant execute on function public.tenant_accounts_for_contract(uuid) to authenticated;

-- Replace the common request guard: all history, upload and submit RPCs inherit this check.
create or replace function public.tenant_request_verify_occupant(
 p_contract_id uuid,p_room_code text,p_phone text,p_for_write boolean default true
) returns text language plpgsql stable security definer set search_path=public as $$
declare v_name text;
begin
 if not public.tenant_can_access(p_contract_id) then raise exception 'Bạn không có quyền truy cập phòng này.'; end if;
 select t.full_name into v_name from tenant_login_grants g join tenants t on t.id=g.tenant_id
 join contracts c on c.id=g.contract_id join rooms r on r.id=c.room_id join properties p on p.id=r.property_id
 where g.user_id=auth.uid() and not g.revoked and g.contract_id=p_contract_id
   and upper(trim(r.code))=upper(trim(p_room_code)) and trim(t.phone)=trim(p_phone)
   and (not p_for_write or p.tenant_portal_allow_requests) limit 1;
 if v_name is null then raise exception 'Bạn không có quyền truy cập hoặc gửi yêu cầu cho phòng này.'; end if;
 return v_name;
end $$;
revoke all on function public.tenant_request_verify_occupant(uuid,text,text,boolean) from public,anon,authenticated;

create or replace function public.tenant_request_can_upload(p_path text)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from tenant_request_upload_batches b where p_path=any(b.photo_paths)
   and b.expires_at>clock_timestamp() and b.submitted_request_id is null and tenant_can_access(b.contract_id))
$$;
revoke all on function public.tenant_request_can_upload(text) from public,anon;
grant execute on function public.tenant_request_can_upload(text) to authenticated;

-- Completely close legacy public entry points, including all overloads.
do $$ declare f record; begin
 for f in select oid::regprocedure signature from pg_proc where pronamespace='public'::regnamespace
   and proname in ('tenant_portal_lookup','tenant_portal_subscribe_push','tenant_portal_submit_request',
   'tenant_portal_begin_request','tenant_portal_submit_request_v2','tenant_portal_request_history') loop
   execute format('revoke all on function %s from public,anon,authenticated',f.signature);
   if f.signature::text like '%tenant_portal_begin_request(%' or f.signature::text like '%tenant_portal_submit_request_v2(%'
     or f.signature::text like '%tenant_portal_request_history(%' then
     execute format('grant execute on function %s to authenticated',f.signature); end if;
 end loop;
end $$;
-- Evidence verification now runs with the authenticated caller, never service-role identity.
revoke all on function public.tenant_request_verified_photo_paths(uuid,text,text,text[]) from public,anon,service_role;
grant execute on function public.tenant_request_verified_photo_paths(uuid,text,text,text[]) to authenticated;

create or replace function tenant_account_lookup(p_contract_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_contract_id uuid;
  v_show_billing boolean;
  v_allow_requests boolean;
  v_result jsonb;
begin
  if not public.tenant_can_access(p_contract_id) then raise exception 'Bạn không có quyền truy cập phòng này.'; end if;
  select c.id, p.tenant_portal_show_billing, p.tenant_portal_allow_requests
    into v_contract_id, v_show_billing, v_allow_requests
  from contracts c
  join rooms r on r.id = c.room_id
  join properties p on p.id = r.property_id
  join contract_tenants ct on ct.contract_id = c.id
  join tenants t on t.id = ct.tenant_id
  where c.id=p_contract_id and public.tenant_can_access(c.id)
    and exists(select 1 from tenant_login_grants g where g.user_id=auth.uid()
      and g.contract_id=c.id and g.tenant_id=t.id and not g.revoked)
  order by (case when c.status = 'active' then 0 else 1 end), c.created_at desc
  limit 1;

  if v_contract_id is null then
    return null;
  end if;

  select jsonb_build_object(
    'settings', jsonb_build_object(
      'show_billing', v_show_billing,
      'allow_requests', v_allow_requests
    ),
    'property', jsonb_build_object(
      'name', p.name,
      'address', p.address,
      'contact_phone', p.contact_phone
    ),
    'contract', jsonb_build_object(
      'id', c.id,
      'room_code', r.code,
      'start_date', c.start_date,
      'end_date', c.end_date,
      'monthly_rent', case when v_show_billing then c.monthly_rent else null end,
      'deposit_amount', case when v_show_billing then c.deposit_amount else null end,
      'deposit_status', case when v_show_billing then c.deposit_status else null end,
      'status', c.status
    ),
    'tenants', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'full_name', t2.full_name,
        'is_representative', ct2.is_representative
      )), '[]'::jsonb)
      from contract_tenants ct2
      join tenants t2 on t2.id = ct2.tenant_id
      where ct2.contract_id = c.id
    ),
    'invoices', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', i.id,
        'period_month', i.period_month,
        'issue_date', i.issue_date,
        'due_date', i.due_date,
        'subtotal', i.subtotal,
        'previous_balance', i.previous_balance,
        'total', i.total,
        'paid_amount', i.paid_amount,
        'status', i.status,
        'items', (
          select coalesce(jsonb_agg(jsonb_build_object(
            'item_type', ii.item_type,
            'description', ii.description,
            'quantity', ii.quantity,
            'unit_price', ii.unit_price,
            'amount', ii.amount
          )), '[]'::jsonb)
          from invoice_items ii
          where ii.invoice_id = i.id
        )
      ) order by i.period_month desc), '[]'::jsonb)
      from invoices i
      where i.contract_id = c.id
    ) end,
    -- Lịch sử thanh toán THỰC TẾ (tối đa 12 lần gần nhất) — khác với
    -- trạng thái hóa đơn ở trên, đây là các dòng `payments` thật (thu
    -- hóa đơn/thu cọc/hoàn cọc), giống tinh thần "Sổ quỹ" (mục 31.2)
    -- nhưng chỉ cho MỘT hợp đồng.
    'payments', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'kind', pay.kind,
        'amount', pay.amount,
        'method', pay.method,
        'paid_at', pay.paid_at
      ) order by pay.paid_at desc), '[]'::jsonb)
      from (
        select * from payments
        where payments.contract_id = c.id
        order by paid_at desc
        limit 12
      ) pay
    ) end,
    -- Chi tiết chỉ số điện/nước đã ghi của PHÒNG này, tối đa 6 kỳ gần
    -- nhất mỗi loại — `previous_value`/`consumption` tính qua LAG theo
    -- đúng thứ tự kỳ (period_month), KHÔNG giới hạn 6 kỳ trước khi
    -- tính LAG (giới hạn sau, ở vòng ngoài) để kỳ thứ 6 vẫn có đủ chỉ
    -- số kỳ trước đó mà so sánh.
    'meter_readings', case when not v_show_billing then '[]'::jsonb else (
      select coalesce(jsonb_agg(jsonb_build_object(
        'meter_type', x.meter_type,
        'period_month', x.period_month,
        'reading_value', x.reading_value,
        'previous_value', x.prev_value,
        'consumption', case when x.prev_value is null then null else x.reading_value - x.prev_value end
      ) order by x.period_month desc, x.meter_type), '[]'::jsonb)
      from (
        select
          meter_type, period_month, reading_value,
          lag(reading_value) over (partition by meter_type order by period_month) as prev_value,
          row_number() over (partition by meter_type order by period_month desc) as rn
        from meter_readings
        where room_id = r.id and period_month >= date_trunc('month',c.start_date)::date
      ) x
      where x.rn <= 6
    ) end,
    -- Dịch vụ đang gán cho hợp đồng — TÊN/số lượng luôn hiện (giống
    -- tiện nghi phòng, không phải số liệu tài chính nhạy cảm), đơn
    -- giá/thành tiền chỉ hiện khi tenant_portal_show_billing = true.
    'services', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'name', ps.name,
        'billing_type', ps.billing_type,
        'quantity', cs.quantity,
        'unit_price', case when v_show_billing then ps.unit_price else null end,
        'amount', case when v_show_billing then ps.unit_price * cs.quantity else null end,
        'is_active', ps.is_active
      )), '[]'::jsonb)
      from contract_services cs
      join property_services ps on ps.id = cs.service_id
      where cs.contract_id = c.id
    ),
    'requests', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'category', tr.category,
        'description', tr.description,
        'status', tr.status,
        'landlord_note', tr.landlord_note,
        'created_at', tr.created_at
      ) order by tr.created_at desc), '[]'::jsonb)
      from (
        select * from tenant_requests
        where tenant_requests.contract_id = c.id
        order by created_at desc
        limit 3
      ) tr
    )
  ) into v_result
  from contracts c
  join rooms r on r.id = c.room_id
  join properties p on p.id = r.property_id
  where c.id = v_contract_id;

  return v_result;
end;
$$;
revoke all on function public.tenant_account_lookup(uuid) from public,anon;
grant execute on function public.tenant_account_lookup(uuid) to authenticated;

alter table public.push_subscriptions add column if not exists tenant_user_id uuid references auth.users(id) on delete cascade;
-- Old anonymous browser subscriptions have no proven identity. Require re-subscription.
delete from public.push_subscriptions where contract_id is not null and tenant_user_id is null;

create or replace function public.tenant_account_subscribe_push(
 p_contract_id uuid,p_endpoint text,p_p256dh text,p_auth_key text
) returns jsonb language plpgsql security definer set search_path=public as $$
begin
 if not public.tenant_can_access(p_contract_id) then raise exception 'Không có quyền truy cập phòng này.'; end if;
 if p_endpoint !~ '^https://' or length(p_endpoint)>2048 or length(p_p256dh)>300 or length(p_auth_key)>300
   then raise exception 'Thông tin đăng ký không hợp lệ.'; end if;
 insert into push_subscriptions(contract_id,endpoint,p256dh,auth_key,tenant_user_id) values(p_contract_id,p_endpoint,p_p256dh,p_auth_key,auth.uid())
 on conflict(endpoint) do update set contract_id=excluded.contract_id,p256dh=excluded.p256dh,auth_key=excluded.auth_key,tenant_user_id=excluded.tenant_user_id
 where push_subscriptions.contract_id is not null and push_subscriptions.tenant_user_id=auth.uid();
 if not found then raise exception 'Trình duyệt này đã đăng ký thông báo cho tài khoản khác.'; end if;
 return jsonb_build_object('ok',true,'message','Đã bật thông báo.');
end $$;
revoke all on function public.tenant_account_subscribe_push(uuid,text,text,text) from public,anon;
grant execute on function public.tenant_account_subscribe_push(uuid,text,text,text) to authenticated;

create or replace function public.tenant_push_recipients(p_contract_id uuid)
returns setof public.push_subscriptions language sql stable security definer set search_path=public as $$
 select s.* from push_subscriptions s where s.contract_id=p_contract_id
   and public.tenant_has_contract(s.tenant_user_id,s.contract_id)
$$;
revoke all on function public.tenant_push_recipients(uuid) from public,anon,authenticated;
grant execute on function public.tenant_push_recipients(uuid) to service_role;
notify pgrst,'reload schema';
commit;
