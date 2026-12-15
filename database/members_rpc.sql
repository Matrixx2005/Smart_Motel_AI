-- =========================================================
-- PHÂN QUYỀN NHÂN VIÊN (invite_property_member, list_property_members)
-- Chạy SAU KHI đã chạy supabase_migration.sql + rls_policies_part2.sql
--   (cần enum member_role, bảng property_members, hàm phụ
--   is_property_owner đã tạo ở các file đó).
--
-- `property_members` (owner/manager/staff) đã có sẵn từ đầu và RLS đã
-- phân quyền đầy đủ cho mọi bảng dữ liệu (owner/manager sửa được,
-- staff chỉ xem + ghi chỉ số điện nước + thu tiền) — nhưng CHƯA có
-- cách nào trong app để chủ trọ THÊM một nhân viên vào nhà trọ của
-- mình, vì:
--   1. Thêm thành viên cần biết user_id của người được mời, nhưng ứng
--      dụng chỉ có email của họ — không có cách tra email -> user_id
--      từ phía client (bảng auth.users không cho client truy vấn).
--   2. Hiển thị danh sách thành viên kèm email cũng cần đọc
--      auth.users, cũng không truy vấn được trực tiếp từ client.
-- Hai hàm `security definer` dưới đây giải quyết đúng hai việc đó,
-- tự kiểm tra quyền bên trong hàm (không dựa vào RLS vì đã bỏ qua RLS).
-- =========================================================

-- ---------------------------------------------------------------
-- 1. invite_property_member: thêm (hoặc đổi vai trò) một thành viên
--    bằng email. Chỉ OWNER của nhà trọ được gọi. Người được mời PHẢI
--    đã có tài khoản (đăng ký qua /register) từ trước — hàm không tạo
--    tài khoản mới.
-- ---------------------------------------------------------------

create or replace function invite_property_member(
  p_property_id uuid,
  p_email text,
  p_role member_role default 'staff'
)
returns table (user_id uuid, full_name text, role member_role)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid;
begin
  if not is_property_owner(p_property_id) then
    raise exception 'FORBIDDEN: Chỉ chủ sở hữu nhà trọ mới được thêm thành viên.';
  end if;

  select id into v_user_id from auth.users where lower(email) = lower(trim(p_email)) limit 1;
  if v_user_id is null then
    raise exception 'EMAIL_NOT_FOUND: Không tìm thấy tài khoản với email này. Người được mời cần tự đăng ký tài khoản (trang Đăng ký) trước khi bạn mời.';
  end if;

  if v_user_id = auth.uid() then
    raise exception 'SELF_INVITE: Bạn không thể tự mời chính mình.';
  end if;

  insert into property_members (property_id, user_id, role)
  values (p_property_id, v_user_id, p_role)
  on conflict (property_id, user_id) do update set role = excluded.role;

  return query
    select u.id, u.full_name, pm.role
    from property_members pm
    join users u on u.id = pm.user_id
    where pm.property_id = p_property_id and pm.user_id = v_user_id;
end;
$$;

grant execute on function invite_property_member(uuid, text, member_role) to authenticated;

-- ---------------------------------------------------------------
-- 2. list_property_members: danh sách thành viên kèm email — bất kỳ
--    thành viên nào của nhà trọ cũng xem được (tự kiểm tra bên trong
--    hàm bằng điều kiện trong WHERE, vì security definer bỏ qua RLS).
-- ---------------------------------------------------------------

create or replace function list_property_members(p_property_id uuid)
returns table (
  user_id uuid,
  full_name text,
  phone text,
  email text,
  role member_role,
  joined_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select u.id, u.full_name, u.phone, au.email, pm.role, pm.created_at
  from property_members pm
  join users u on u.id = pm.user_id
  join auth.users au on au.id = pm.user_id
  where pm.property_id = p_property_id
    and exists (
      select 1 from property_members me
      where me.property_id = p_property_id and me.user_id = auth.uid()
    )
  order by pm.created_at asc;
$$;

grant execute on function list_property_members(uuid) to authenticated;

-- =========================================================
-- END OF members_rpc.sql
-- =========================================================
