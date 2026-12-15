-- =========================================================
-- CHI PHÍ & LỢI NHUẬN (expenses)
-- ĐÃ TỒN TẠI SẴN TRÊN SUPABASE khi phiên làm việc này kiểm tra lại
-- (xác minh bằng truy vấn information_schema.columns +
-- pg_policies — bảng, enum và RLS policy bên dưới đều đã có, tạo ra
-- từ một phiên làm việc trước đó). File này được viết lại để GHI LẠI
-- CHÍNH XÁC cấu trúc đang chạy thật trên Supabase (không phải một
-- migration còn chờ chạy) — nếu bạn setup lại Supabase từ đầu (project
-- mới), chạy file này để tạo lại y hệt.
--
-- Trước tính năng này, nhà trọ chỉ ghi nhận DOANH THU (qua payments),
-- không có nơi ghi nhận CHI PHÍ, nên trang Báo cáo không tính được lợi
-- nhuận thực. Bảng `expenses` độc lập với invoices/payments — chi phí
-- không gắn với phòng/hợp đồng cụ thể nào, chỉ gắn với nhà trọ
-- (property_id) và một ngày phát sinh (expense_date).
-- =========================================================

create type expense_category as enum (
  'electricity_common', -- Điện khu chung
  'water_common',        -- Nước khu chung
  'repair',              -- Sửa chữa, bảo trì
  'salary',              -- Lương nhân viên
  'tax',                 -- Thuế, phí
  'cleaning',            -- Vệ sinh chung
  'internet',            -- Internet, wifi tổng
  'other'                -- Khác
);

create table expenses (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references properties (id) on delete cascade,
  category expense_category not null default 'other',
  description text,
  amount bigint not null check (amount > 0),
  expense_date date not null default current_date,
  created_by uuid references users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Truy vấn chính (trang Chi phí, báo cáo) luôn lọc theo
-- property_id + khoảng ngày -> gộp một index duy nhất phục vụ cả hai.
create index idx_expenses_property_date on expenses (property_id, expense_date);

create trigger trg_expenses_updated_at
  before update on expenses
  for each row execute function set_updated_at();

-- =========================================================
-- RLS: xem = mọi thành viên nhà trọ; thêm/sửa/xóa = chỉ owner/manager
-- (giống property_rates, property_services — đây là dữ liệu tài chính
-- tổng, không phải việc staff ghi chỉ số/thu tiền hàng ngày).
-- =========================================================

alter table expenses enable row level security;

create policy expenses_select on expenses
  for select using (is_property_member(property_id));

create policy expenses_insert on expenses
  for insert with check (is_property_manager_or_owner(property_id));

create policy expenses_update on expenses
  for update using (is_property_manager_or_owner(property_id));

create policy expenses_delete on expenses
  for delete using (is_property_manager_or_owner(property_id));

-- =========================================================
-- END OF expenses.sql
-- =========================================================
