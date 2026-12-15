-- =========================================================
-- RLS POLICIES - PHẦN 2
-- Chạy SAU KHI đã chạy supabase_migration.sql
--
-- Phần 1 (supabase_migration.sql) mới chỉ có policy mẫu cho
-- properties (select/update/insert) và rooms (all). File này:
--   1. Thêm policy DELETE cho properties.
--   2. Thay policy "rooms_all" bằng policy chi tiết theo vai trò
--      (owner/manager được sửa/xóa, staff chỉ được xem).
--   3. Thêm policy đầy đủ cho toàn bộ các bảng còn lại.
--   4. Bật RLS và thêm policy cho bảng `users` (chưa có ở phần 1).
--   5. Bật RLS cho `audit_logs` (bị sót ở phần 1).
--
-- Quy tắc phân quyền áp dụng:
--   - owner, manager: xem + sửa + xóa mọi dữ liệu trong nhà trọ của mình.
--   - staff: xem mọi dữ liệu; được TẠO chỉ số điện nước (meter_readings)
--     và thu tiền (payments), nhưng KHÔNG được xóa, không được sửa
--     phòng/hợp đồng/giá.
-- =========================================================

-- =========================================================
-- 1. HÀM PHỤ (SECURITY DEFINER để đọc xuyên bảng dù RLS đang bật)
-- =========================================================

create or replace function get_room_property(p_room_id uuid)
returns uuid as $$
  select property_id from rooms where id = p_room_id;
$$ language sql stable security definer;

create or replace function get_contract_property(p_contract_id uuid)
returns uuid as $$
  select r.property_id
  from contracts c
  join rooms r on r.id = c.room_id
  where c.id = p_contract_id;
$$ language sql stable security definer;

create or replace function get_invoice_property(p_invoice_id uuid)
returns uuid as $$
  select r.property_id
  from invoices i
  join rooms r on r.id = i.room_id
  where i.id = p_invoice_id;
$$ language sql stable security definer;

create or replace function is_property_manager_or_owner(p_property_id uuid)
returns boolean as $$
  select exists (
    select 1 from property_members
    where property_id = p_property_id
      and user_id = auth.uid()
      and role in ('owner', 'manager')
  );
$$ language sql stable security definer;

create or replace function is_property_owner(p_property_id uuid)
returns boolean as $$
  select exists (
    select 1 from property_members
    where property_id = p_property_id
      and user_id = auth.uid()
      and role = 'owner'
  );
$$ language sql stable security definer;

-- =========================================================
-- 2. PROPERTIES: thêm DELETE (chỉ owner)
-- =========================================================

create policy properties_delete on properties
  for delete using (is_property_owner(id));

-- =========================================================
-- 3. ROOMS: thay policy cũ (quá rộng) bằng policy theo vai trò
-- =========================================================

drop policy if exists rooms_all on rooms;

create policy rooms_select on rooms
  for select using (is_property_member(property_id));

create policy rooms_insert on rooms
  for insert with check (is_property_manager_or_owner(property_id));

create policy rooms_update on rooms
  for update using (is_property_manager_or_owner(property_id));

create policy rooms_delete on rooms
  for delete using (is_property_manager_or_owner(property_id));

-- =========================================================
-- 4. PROPERTY_RATES
-- =========================================================

create policy property_rates_select on property_rates
  for select using (is_property_member(property_id));

create policy property_rates_insert on property_rates
  for insert with check (is_property_manager_or_owner(property_id));

create policy property_rates_update on property_rates
  for update using (is_property_manager_or_owner(property_id));

create policy property_rates_delete on property_rates
  for delete using (is_property_manager_or_owner(property_id));

-- =========================================================
-- 5. PROPERTY_SERVICES
-- =========================================================

create policy property_services_select on property_services
  for select using (is_property_member(property_id));

create policy property_services_insert on property_services
  for insert with check (is_property_manager_or_owner(property_id));

create policy property_services_update on property_services
  for update using (is_property_manager_or_owner(property_id));

create policy property_services_delete on property_services
  for delete using (is_property_manager_or_owner(property_id));

-- =========================================================
-- 6. TENANTS: thuộc quyền quản lý của owner_id (người tạo hồ sơ)
-- =========================================================

create policy tenants_select on tenants
  for select using (owner_id = auth.uid());

create policy tenants_insert on tenants
  for insert with check (owner_id = auth.uid());

create policy tenants_update on tenants
  for update using (owner_id = auth.uid());

create policy tenants_delete on tenants
  for delete using (owner_id = auth.uid());

-- =========================================================
-- 7. CONTRACTS
-- =========================================================

create policy contracts_select on contracts
  for select using (is_property_member(get_room_property(room_id)));

create policy contracts_insert on contracts
  for insert with check (is_property_manager_or_owner(get_room_property(room_id)));

create policy contracts_update on contracts
  for update using (is_property_manager_or_owner(get_room_property(room_id)));

create policy contracts_delete on contracts
  for delete using (is_property_manager_or_owner(get_room_property(room_id)));

-- =========================================================
-- 8. CONTRACT_TENANTS
-- =========================================================

create policy contract_tenants_select on contract_tenants
  for select using (is_property_member(get_contract_property(contract_id)));

create policy contract_tenants_insert on contract_tenants
  for insert with check (is_property_manager_or_owner(get_contract_property(contract_id)));

create policy contract_tenants_update on contract_tenants
  for update using (is_property_manager_or_owner(get_contract_property(contract_id)));

create policy contract_tenants_delete on contract_tenants
  for delete using (is_property_manager_or_owner(get_contract_property(contract_id)));

-- =========================================================
-- 9. CONTRACT_SERVICES
-- =========================================================

create policy contract_services_select on contract_services
  for select using (is_property_member(get_contract_property(contract_id)));

create policy contract_services_insert on contract_services
  for insert with check (is_property_manager_or_owner(get_contract_property(contract_id)));

create policy contract_services_update on contract_services
  for update using (is_property_manager_or_owner(get_contract_property(contract_id)));

create policy contract_services_delete on contract_services
  for delete using (is_property_manager_or_owner(get_contract_property(contract_id)));

-- =========================================================
-- 10. METER_READINGS: staff được nhập chỉ số, không được xóa
-- =========================================================

create policy meter_readings_select on meter_readings
  for select using (is_property_member(get_room_property(room_id)));

create policy meter_readings_insert on meter_readings
  for insert with check (is_property_member(get_room_property(room_id)));

create policy meter_readings_update on meter_readings
  for update using (is_property_member(get_room_property(room_id)));

create policy meter_readings_delete on meter_readings
  for delete using (is_property_manager_or_owner(get_room_property(room_id)));

-- =========================================================
-- 11. INVOICES
-- =========================================================

create policy invoices_select on invoices
  for select using (is_property_member(get_room_property(room_id)));

create policy invoices_insert on invoices
  for insert with check (is_property_manager_or_owner(get_room_property(room_id)));

create policy invoices_update on invoices
  for update using (is_property_manager_or_owner(get_room_property(room_id)));

create policy invoices_delete on invoices
  for delete using (is_property_manager_or_owner(get_room_property(room_id)));

-- =========================================================
-- 12. INVOICE_ITEMS
-- =========================================================

create policy invoice_items_select on invoice_items
  for select using (is_property_member(get_invoice_property(invoice_id)));

create policy invoice_items_insert on invoice_items
  for insert with check (is_property_manager_or_owner(get_invoice_property(invoice_id)));

create policy invoice_items_update on invoice_items
  for update using (is_property_manager_or_owner(get_invoice_property(invoice_id)));

create policy invoice_items_delete on invoice_items
  for delete using (is_property_manager_or_owner(get_invoice_property(invoice_id)));

-- =========================================================
-- 13. PAYMENTS: staff được ghi nhận thu tiền, không được xóa
-- =========================================================

create policy payments_select on payments
  for select using (is_property_member(get_contract_property(contract_id)));

create policy payments_insert on payments
  for insert with check (is_property_member(get_contract_property(contract_id)));

create policy payments_update on payments
  for update using (is_property_manager_or_owner(get_contract_property(contract_id)));

create policy payments_delete on payments
  for delete using (is_property_manager_or_owner(get_contract_property(contract_id)));

-- =========================================================
-- 14. PROPERTY_MEMBERS: chỉ owner thêm/sửa/xóa thành viên
-- =========================================================

create policy property_members_select on property_members
  for select using (is_property_member(property_id));

create policy property_members_insert on property_members
  for insert with check (is_property_owner(property_id));

create policy property_members_update on property_members
  for update using (is_property_owner(property_id));

create policy property_members_delete on property_members
  for delete using (is_property_owner(property_id));

-- =========================================================
-- 15. AUDIT_LOGS: bị sót RLS ở phần 1 — bật và chỉ cho owner/manager xem
-- =========================================================

alter table audit_logs enable row level security;

create policy audit_logs_select on audit_logs
  for select using (
    property_id is not null and is_property_manager_or_owner(property_id)
  );

-- Không có policy insert/update/delete cho audit_logs: bảng này chỉ
-- được ghi bởi trigger hoặc service_role (bỏ qua RLS), không cho phép
-- client chỉnh sửa trực tiếp qua anon/authenticated key.

-- =========================================================
-- 16. USERS: bật RLS, mỗi người thấy hồ sơ của mình và đồng nghiệp
--     cùng nhà trọ (để hiển thị tên nhân viên trong UI)
-- =========================================================

alter table users enable row level security;

create policy users_select_self on users
  for select using (id = auth.uid());

create policy users_select_co_members on users
  for select using (
    exists (
      select 1
      from property_members pm1
      join property_members pm2 on pm1.property_id = pm2.property_id
      where pm1.user_id = auth.uid()
        and pm2.user_id = users.id
    )
  );

create policy users_insert_self on users
  for insert with check (id = auth.uid());

create policy users_update_self on users
  for update using (id = auth.uid());

-- =========================================================
-- 17. TRIGGER: tự tạo hồ sơ `users` khi có người đăng ký mới
--     (bổ sung phần còn thiếu đã ghi chú trong README)
-- =========================================================

create or replace function handle_new_auth_user()
returns trigger as $$
begin
  insert into public.users (id, full_name, phone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    new.raw_user_meta_data ->> 'phone'
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function handle_new_auth_user();

-- =========================================================
-- END OF RLS POLICIES - PHẦN 2
-- =========================================================
