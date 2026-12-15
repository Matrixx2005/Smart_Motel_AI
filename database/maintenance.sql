-- Tính năng "Nhắc nhở bảo trì định kỳ": lịch bảo trì/kiểm tra định kỳ
-- cho từng phòng hoặc toàn nhà trọ (thay bình nóng lạnh, bảo trì máy
-- lạnh, kiểm tra PCCC, thay lọc nước...). Mỗi task có thể lặp lại theo
-- chu kỳ (số ngày) — sau khi đánh "Hoàn thành", `next_due_date` tự
-- cộng thêm `recurrence_days` để tạo nhắc nhở cho lần kế tiếp.

create type maintenance_status as enum ('pending', 'completed', 'skipped');

create table maintenance_tasks (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references properties(id) on delete cascade,
  -- NULL = áp dụng cho toàn nhà trọ (ví dụ: kiểm tra PCCC chung), không
  -- NULL = áp dụng riêng cho 1 phòng (ví dụ: bảo trì máy lạnh phòng 101).
  room_id uuid references rooms(id) on delete cascade,
  title text not null check (char_length(trim(title)) > 0),
  notes text,
  -- Số ngày lặp lại sau khi hoàn thành — NULL = việc một lần, không lặp.
  recurrence_days integer check (recurrence_days is null or recurrence_days > 0),
  next_due_date date not null,
  status maintenance_status not null default 'pending',
  last_completed_at timestamptz,
  created_by uuid references users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index maintenance_tasks_property_due_idx
  on maintenance_tasks (property_id, next_due_date)
  where status = 'pending';

create trigger trg_maintenance_tasks_updated_at
  before update on maintenance_tasks
  for each row execute function set_updated_at();

alter table maintenance_tasks enable row level security;

create policy maintenance_tasks_select on maintenance_tasks
  for select using (is_property_member(property_id));

-- Nhân viên (staff) chỉ được XEM lịch bảo trì, không được tạo/sửa/xóa —
-- giống rooms/contracts/expenses, chỉ owner/manager mới lên lịch được.
create policy maintenance_tasks_insert on maintenance_tasks
  for insert with check (is_property_manager_or_owner(property_id));

create policy maintenance_tasks_update on maintenance_tasks
  for update using (is_property_manager_or_owner(property_id));

create policy maintenance_tasks_delete on maintenance_tasks
  for delete using (is_property_manager_or_owner(property_id));

grant select, insert, update, delete on maintenance_tasks to authenticated;
