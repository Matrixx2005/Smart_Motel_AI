-- Tính năng "Phụ lục hợp đồng": ghi lại các lần thay đổi điều khoản
-- của MỘT hợp đồng đang có (đổi giá thuê, đổi người thuê đại diện,
-- đổi thời hạn, hoặc thay đổi khác) — KHÔNG tạo hợp đồng mới, giữ
-- nguyên lịch sử để tra cứu/in phụ lục khi cần, khác với "Gia hạn"
-- (renew_contract_dialog.dart, vốn chỉ đổi ngày hết hạn và không ghi
-- lại giá trị cũ).

create type contract_amendment_type as enum ('rent_change', 'term_change', 'tenant_change', 'other');

create table contract_amendments (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references contracts(id) on delete cascade,
  amendment_type contract_amendment_type not null,
  effective_date date not null,
  -- Mô tả ngắn hiển thị trong lịch sử, ví dụ "Tăng giá thuê từ 2,500,000đ
  -- lên 3,000,000đ theo thỏa thuận hai bên".
  description text not null check (char_length(trim(description)) > 0),
  -- Giá trị cũ/mới dạng số — CHỈ áp dụng cho rent_change (đơn vị đồng).
  -- Để NULL với các loại khác; UI tự hiển thị/ẩn theo amendment_type.
  old_monthly_rent bigint check (old_monthly_rent is null or old_monthly_rent >= 0),
  new_monthly_rent bigint check (new_monthly_rent is null or new_monthly_rent >= 0),
  -- Ngày hết hạn cũ/mới — CHỈ áp dụng cho term_change.
  old_end_date date,
  new_end_date date,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);

create index contract_amendments_contract_idx
  on contract_amendments (contract_id, effective_date);

alter table contract_amendments enable row level security;

create policy contract_amendments_select on contract_amendments
  for select using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = contract_amendments.contract_id
        and is_property_member(r.property_id)
    )
  );

-- Giống phần sửa/xóa hợp đồng: chỉ owner/manager ghi phụ lục được,
-- nhân viên chỉ xem để biết lịch sử thay đổi của hợp đồng.
create policy contract_amendments_insert on contract_amendments
  for insert with check (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = contract_amendments.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

create policy contract_amendments_delete on contract_amendments
  for delete using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = contract_amendments.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

grant select, insert, delete on contract_amendments to authenticated;
