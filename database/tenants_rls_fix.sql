-- ============================================================
-- Sửa giới hạn RLS đã biết (README mục 11): bảng `tenants` trước đây
-- CHỈ dùng `owner_id = auth.uid()` — tức là một nhà trọ có nhiều quản
-- lý (manager/staff) thì những người KHÔNG PHẢI người tạo hồ sơ người
-- thuê sẽ không thấy được người thuê đó, dù họ đang quản lý cùng nhà
-- trọ và có thể thấy hợp đồng/phòng/hóa đơn liên quan — không nhất
-- quán với mô hình quyền theo `property_members` dùng cho mọi bảng
-- khác (rooms, contracts, invoices...).
--
-- Cách sửa: GIỮ `owner_id = auth.uid()` làm điều kiện (người tạo luôn
-- thấy/sửa được hồ sơ do mình tạo, kể cả khi CHƯA gắn vào hợp đồng
-- nào), và THÊM điều kiện phụ: ai đang là owner/manager/staff của nhà
-- trọ có hợp đồng đang gắn người thuê đó (qua contract_tenants ->
-- contracts -> rooms.property_id) cũng xem được; owner/manager (không
-- phải staff) của nhà trọ đó sửa được. INSERT/DELETE giữ nguyên chỉ
-- owner_id — tạo mới và xóa cứng vẫn thuộc về người tạo hồ sơ, tránh
-- xáo trộn quyền sở hữu dữ liệu cá nhân người thuê (app chỉ dùng xóa
-- MỀM qua UPDATE deleted_at, không dùng DELETE thật — xem
-- `TenantRepository.softDeleteTenant`).

drop policy if exists tenants_select on tenants;
drop policy if exists tenants_update on tenants;

create policy tenants_select on tenants
  for select using (
    owner_id = auth.uid()
    or exists (
      select 1
      from contract_tenants ct
      join contracts c on c.id = ct.contract_id
      where ct.tenant_id = tenants.id
        and is_property_member(get_room_property(c.room_id))
    )
  );

create policy tenants_update on tenants
  for update using (
    owner_id = auth.uid()
    or exists (
      select 1
      from contract_tenants ct
      join contracts c on c.id = ct.contract_id
      where ct.tenant_id = tenants.id
        and is_property_manager_or_owner(get_room_property(c.room_id))
    )
  );
