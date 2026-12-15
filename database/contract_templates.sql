-- Tính năng "Mẫu hợp đồng tùy biến": chủ trọ tự soạn nội dung các
-- điều khoản chung (quyền/nghĩa vụ hai bên, quy định chung...) MỘT
-- LẦN cho cả nhà trọ, hệ thống tự điền các placeholder
-- ({{tenant_name}}, {{room_code}}, {{monthly_rent}}...) khi xuất PDF
-- hợp đồng cho từng hợp đồng cụ thể — xem
-- `lib/features/tenants/data/contract_template_renderer.dart`.
--
-- Mỗi nhà trọ chỉ có TỐI ĐA 1 mẫu đang dùng (not null unique
-- property_id) — đơn giản hóa cho MVP, đủ dùng vì nội dung điều
-- khoản chung thường giống nhau cho mọi phòng trong 1 nhà trọ.

create table contract_templates (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null unique references properties(id) on delete cascade,
  -- Nội dung dạng văn bản thô (không rich text) chứa các placeholder
  -- dạng {{ten_bien}} — xem danh sách placeholder hỗ trợ trong
  -- `ContractTemplateRenderer.supportedPlaceholders`.
  content text not null default '',
  updated_by uuid references users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger trg_contract_templates_updated_at
  before update on contract_templates
  for each row execute function set_updated_at();

alter table contract_templates enable row level security;

create policy contract_templates_select on contract_templates
  for select using (is_property_member(property_id));

-- Giống property_rates/property_services: chỉ owner/manager soạn mẫu
-- được, nhân viên chỉ xem/dùng để xuất PDF, không sửa nội dung mẫu.
create policy contract_templates_insert on contract_templates
  for insert with check (is_property_manager_or_owner(property_id));

create policy contract_templates_update on contract_templates
  for update using (is_property_manager_or_owner(property_id));

create policy contract_templates_delete on contract_templates
  for delete using (is_property_manager_or_owner(property_id));

grant select, insert, update, delete on contract_templates to authenticated;
