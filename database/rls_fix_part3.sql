-- =========================================================
-- RLS FIX - PHẦN 3
-- Chạy SAU KHI đã chạy supabase_migration.sql + rls_policies_part2.sql
--
-- Phát hiện khi xây tính năng "tạo nhà trọ đầu tiên" (onboarding):
-- luồng tạo property gồm 2 bước (insert vào `properties`, rồi insert
-- vào `property_members` với role='owner') bị vướng 2 lỗi "con gà quả
-- trứng" do policy cũ:
--
-- 1. `properties_select` cũ chỉ cho xem khi đã là `property_member`.
--    Nhưng ngay sau khi insert xong `properties`, property_members
--    CHƯA có dòng nào -> Postgres không trả lại được row vừa insert
--    (RETURNING bị lọc theo policy SELECT) -> app tưởng insert thất bại.
--
-- 2. `property_members_insert` cũ chỉ cho phép owner/manager HIỆN CÓ
--    thêm thành viên. Nhưng người vừa tạo property thì CHƯA là owner
--    trong property_members (đó chính là dòng họ đang cố insert) ->
--    bị chặn, không tự thêm mình làm owner đầu tiên được.
-- =========================================================

-- 1. Cho phép chủ sở hữu (owner_id trên bảng properties) luôn thấy
--    property của mình, không phụ thuộc property_members.
drop policy if exists properties_select on properties;

create policy properties_select on properties
  for select using (
    is_property_member(id) or owner_id = auth.uid()
  );

-- 2. Cho phép chủ sở hữu tự thêm mình làm thành viên đầu tiên của
--    property họ vừa tạo (vẫn giữ nguyên quyền owner/manager hiện có
--    thêm người khác như cũ).
drop policy if exists property_members_insert on property_members;

create policy property_members_insert on property_members
  for insert with check (
    is_property_owner(property_id)
    or (
      user_id = auth.uid()
      and exists (
        select 1 from properties p
        where p.id = property_id and p.owner_id = auth.uid()
      )
    )
  );

-- =========================================================
-- END OF RLS FIX - PHẦN 3
-- =========================================================
