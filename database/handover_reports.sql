-- Tính năng "Biên bản bàn giao phòng": lập biên bản khi người thuê
-- dọn VÀO (check_in, đối chiếu tài sản còn đủ/đúng tình trạng) hoặc
-- dọn RA (check_out, đối chiếu lại để tính đền bù nếu hư hỏng/mất) —
-- gắn với một hợp đồng cụ thể. Danh sách tài sản đối chiếu lấy từ
-- `room_assets` (database/room_assets.sql) đã có sẵn, không tạo lại
-- bảng tài sản riêng cho biên bản.

create type handover_type as enum ('check_in', 'check_out');

create table handover_reports (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references contracts(id) on delete cascade,
  handover_type handover_type not null,
  handover_date date not null default current_date,
  notes text,
  -- Tổng tiền đền bù do tài sản hư hỏng/mất, trừ vào tiền cọc lúc trả
  -- phòng — chỉ áp dụng cho check_out, nhập tay (tự tính gợi ý ở UI
  -- từ chênh lệch `estimated_value` của các dòng `damaged`/`missing`,
  -- nhưng chủ trọ có thể sửa lại số cuối cùng).
  compensation_amount bigint check (compensation_amount is null or compensation_amount >= 0),
  -- Ảnh chữ ký xác nhận của người thuê/chủ trọ — lưu base64 PNG trực
  -- tiếp trong cột (ảnh chữ ký rất nhỏ, vài KB, không cần Storage +
  -- signed URL như ảnh phòng thật ở `room_photos`).
  tenant_signature text,
  landlord_signature text,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);

create index handover_reports_contract_idx on handover_reports (contract_id);

alter table handover_reports enable row level security;

create policy handover_reports_select on handover_reports
  for select using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = handover_reports.contract_id
        and is_property_member(r.property_id)
    )
  );

-- Giống contract_amendments: chỉ owner/manager lập biên bản được.
create policy handover_reports_insert on handover_reports
  for insert with check (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = handover_reports.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

create policy handover_reports_update on handover_reports
  for update using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = handover_reports.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

create policy handover_reports_delete on handover_reports
  for delete using (
    exists (
      select 1 from contracts c
      join rooms r on r.id = c.room_id
      where c.id = handover_reports.contract_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

grant select, insert, update, delete on handover_reports to authenticated;

-- Từng dòng đối chiếu tài sản trong MỘT biên bản — snapshot tình
-- trạng tài sản tại thời điểm bàn giao, tách khỏi `room_assets` (bảng
-- đó lưu tình trạng HIỆN TẠI, có thể bị sửa/xóa sau; bảng này giữ lại
-- lịch sử tình trạng tại đúng thời điểm lập biên bản).
create table handover_report_items (
  id uuid primary key default gen_random_uuid(),
  handover_report_id uuid not null references handover_reports(id) on delete cascade,
  room_asset_id uuid references room_assets(id) on delete set null,
  asset_name text not null,
  condition room_asset_condition not null,
  note text
);

create index handover_report_items_report_idx on handover_report_items (handover_report_id);

alter table handover_report_items enable row level security;

create policy handover_report_items_select on handover_report_items
  for select using (
    exists (
      select 1 from handover_reports hr
      join contracts c on c.id = hr.contract_id
      join rooms r on r.id = c.room_id
      where hr.id = handover_report_items.handover_report_id
        and is_property_member(r.property_id)
    )
  );

create policy handover_report_items_insert on handover_report_items
  for insert with check (
    exists (
      select 1 from handover_reports hr
      join contracts c on c.id = hr.contract_id
      join rooms r on r.id = c.room_id
      where hr.id = handover_report_items.handover_report_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

create policy handover_report_items_delete on handover_report_items
  for delete using (
    exists (
      select 1 from handover_reports hr
      join contracts c on c.id = hr.contract_id
      join rooms r on r.id = c.room_id
      where hr.id = handover_report_items.handover_report_id
        and is_property_manager_or_owner(r.property_id)
    )
  );

grant select, insert, delete on handover_report_items to authenticated;
