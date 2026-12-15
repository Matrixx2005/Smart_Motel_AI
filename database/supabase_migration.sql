-- =========================================================
-- NHA TRO MANAGEMENT - DATABASE MIGRATION
-- PostgreSQL / Supabase
-- =========================================================

-- Bật extension cần thiết
create extension if not exists "pgcrypto";

-- =========================================================
-- 1. ENUM TYPES
-- =========================================================

create type member_role as enum ('owner', 'manager', 'staff');
create type room_status as enum ('available', 'occupied', 'maintenance');
create type meter_type as enum ('electricity', 'water');
create type service_billing_type as enum ('per_room', 'per_person', 'per_vehicle');
create type deposit_status as enum ('held', 'partially_refunded', 'refunded');
create type contract_status as enum ('active', 'ended');
create type invoice_status as enum ('draft', 'issued', 'partially_paid', 'paid', 'overdue', 'void');
create type invoice_item_type as enum ('rent', 'electricity', 'water', 'service', 'late_fee', 'other');
create type payment_kind as enum ('invoice', 'deposit', 'deposit_refund', 'other');
create type payment_method as enum ('cash', 'bank_transfer', 'other');
create type audit_action as enum ('insert', 'update', 'delete');

-- =========================================================
-- 2. USERS & MEMBERSHIP
-- =========================================================

-- Bảng profile, gắn 1-1 với auth.users của Supabase
create table users (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  phone text,
  created_at timestamptz not null default now()
);

create table properties (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  address text,
  owner_id uuid not null references users (id),
  default_billing_day smallint not null default 1,
  default_due_day smallint not null default 10,
  currency char(3) not null default 'VND',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table property_members (
  property_id uuid not null references properties (id) on delete cascade,
  user_id uuid not null references users (id) on delete cascade,
  role member_role not null default 'staff',
  created_at timestamptz not null default now(),
  primary key (property_id, user_id)
);

-- =========================================================
-- 3. PROPERTY SETUP: ROOMS, RATES, SERVICES
-- =========================================================

create table rooms (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references properties (id) on delete cascade,
  code text not null,
  floor smallint,
  area_m2 numeric(6,2),
  base_rent bigint not null default 0,
  status room_status not null default 'available',
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (property_id, code)
);

create table property_rates (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references properties (id) on delete cascade,
  meter_type meter_type not null,
  unit_price bigint not null,
  effective_from date not null,
  created_at timestamptz not null default now()
);

create table property_services (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null references properties (id) on delete cascade,
  name text not null,
  unit_price bigint not null default 0,
  billing_type service_billing_type not null default 'per_room',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- =========================================================
-- 4. TENANTS & CONTRACTS
-- =========================================================

create table tenants (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references users (id),
  full_name text not null,
  phone text,
  id_number_last4 char(4),
  id_number_encrypted bytea,
  hometown text,
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table contracts (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms (id),
  start_date date not null,
  end_date date,
  monthly_rent bigint not null,
  deposit_amount bigint not null default 0,
  deposit_status deposit_status not null default 'held',
  billing_day smallint,
  status contract_status not null default 'active',
  ended_at date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Chỉ cho phép một hợp đồng active trên mỗi phòng
create unique index one_active_contract_per_room
  on contracts (room_id)
  where status = 'active';

create table contract_tenants (
  contract_id uuid not null references contracts (id) on delete cascade,
  tenant_id uuid not null references tenants (id),
  is_representative boolean not null default false,
  moved_in_at date,
  moved_out_at date,
  primary key (contract_id, tenant_id)
);

create table contract_services (
  contract_id uuid not null references contracts (id) on delete cascade,
  service_id uuid not null references property_services (id),
  quantity smallint not null default 1,
  primary key (contract_id, service_id)
);

-- =========================================================
-- 5. METER READINGS
-- =========================================================

create table meter_readings (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms (id),
  meter_type meter_type not null,
  period_month date not null,
  reading_value numeric(10,2) not null,
  recorded_at timestamptz not null default now(),
  recorded_by uuid references users (id),
  photo_url text,
  unique (room_id, meter_type, period_month)
);

-- Kỳ phải là ngày 1 của tháng
alter table meter_readings
  add constraint meter_readings_period_is_month_start
  check (date_trunc('month', period_month) = period_month);

-- =========================================================
-- 6. INVOICES & PAYMENTS
-- =========================================================

create table invoices (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references contracts (id),
  room_id uuid not null references rooms (id),
  period_month date not null,
  issue_date date,
  due_date date,
  subtotal bigint not null default 0,
  previous_balance bigint not null default 0,
  total bigint not null default 0,
  paid_amount bigint not null default 0,
  status invoice_status not null default 'draft',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (contract_id, period_month)
);

alter table invoices
  add constraint invoices_period_is_month_start
  check (date_trunc('month', period_month) = period_month);

create table invoice_items (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references invoices (id) on delete cascade,
  item_type invoice_item_type not null,
  description text not null,
  quantity numeric(10,2) not null default 1,
  unit_price bigint not null default 0,
  amount bigint not null default 0
);

create table payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid references invoices (id),
  contract_id uuid not null references contracts (id),
  kind payment_kind not null default 'invoice',
  amount bigint not null check (amount > 0),
  method payment_method not null default 'cash',
  paid_at timestamptz not null default now(),
  reference text,
  recorded_by uuid references users (id),
  created_at timestamptz not null default now()
);

-- =========================================================
-- 7. AUDIT LOG
-- =========================================================

create table audit_logs (
  id bigserial primary key,
  property_id uuid,
  user_id uuid,
  table_name text not null,
  record_id uuid,
  action audit_action not null,
  old_data jsonb,
  new_data jsonb,
  created_at timestamptz not null default now()
);

-- =========================================================
-- 8. INDEXES FOR COMMON QUERIES
-- =========================================================

create index idx_rooms_property on rooms (property_id);
create index idx_contracts_room on contracts (room_id);
create index idx_contract_tenants_tenant on contract_tenants (tenant_id);
create index idx_invoices_room_period on invoices (room_id, period_month);
create index idx_invoices_status on invoices (status);
create index idx_payments_invoice on payments (invoice_id);
create index idx_meter_readings_room_period on meter_readings (room_id, period_month);

-- =========================================================
-- 9. TRIGGER: auto-update updated_at
-- =========================================================

create or replace function set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

create trigger trg_properties_updated_at
  before update on properties
  for each row execute function set_updated_at();

create trigger trg_rooms_updated_at
  before update on rooms
  for each row execute function set_updated_at();

create trigger trg_tenants_updated_at
  before update on tenants
  for each row execute function set_updated_at();

create trigger trg_contracts_updated_at
  before update on contracts
  for each row execute function set_updated_at();

create trigger trg_invoices_updated_at
  before update on invoices
  for each row execute function set_updated_at();

-- =========================================================
-- 10. TRIGGER: giữ invoice_items.amount nhất quán
-- =========================================================

create or replace function compute_invoice_item_amount()
returns trigger as $$
begin
  new.amount = round(new.quantity * new.unit_price);
  return new;
end;
$$ language plpgsql;

create trigger trg_invoice_items_amount
  before insert or update on invoice_items
  for each row execute function compute_invoice_item_amount();

-- =========================================================
-- 11. TRIGGER: cập nhật invoices.paid_amount và status khi có payment
-- =========================================================

create or replace function recalc_invoice_after_payment()
returns trigger as $$
declare
  v_invoice_id uuid;
  v_total bigint;
  v_paid bigint;
begin
  v_invoice_id := coalesce(new.invoice_id, old.invoice_id);
  if v_invoice_id is null then
    return coalesce(new, old);
  end if;

  select total into v_total from invoices where id = v_invoice_id;

  select coalesce(sum(amount), 0) into v_paid
  from payments
  where invoice_id = v_invoice_id and kind = 'invoice';

  update invoices
  set paid_amount = v_paid,
      status = case
        when v_paid <= 0 then 'issued'
        when v_paid < v_total then 'partially_paid'
        when v_paid >= v_total then 'paid'
        else status
      end
  where id = v_invoice_id
    and status not in ('void', 'draft');

  return coalesce(new, old);
end;
$$ language plpgsql;

create trigger trg_payments_recalc_insert
  after insert on payments
  for each row execute function recalc_invoice_after_payment();

create trigger trg_payments_recalc_update
  after update on payments
  for each row execute function recalc_invoice_after_payment();

create trigger trg_payments_recalc_delete
  after delete on payments
  for each row execute function recalc_invoice_after_payment();

-- =========================================================
-- 12. ROW LEVEL SECURITY (Supabase)
-- =========================================================

alter table properties enable row level security;
alter table property_members enable row level security;
alter table rooms enable row level security;
alter table property_rates enable row level security;
alter table property_services enable row level security;
alter table tenants enable row level security;
alter table contracts enable row level security;
alter table contract_tenants enable row level security;
alter table contract_services enable row level security;
alter table meter_readings enable row level security;
alter table invoices enable row level security;
alter table invoice_items enable row level security;
alter table payments enable row level security;

-- Hàm phụ: kiểm tra user có phải thành viên của property không
create or replace function is_property_member(p_property_id uuid)
returns boolean as $$
  select exists (
    select 1 from property_members
    where property_id = p_property_id
      and user_id = auth.uid()
  );
$$ language sql stable security definer;

-- Policy mẫu cho properties: chỉ thành viên mới xem/sửa
create policy properties_select on properties
  for select using (is_property_member(id));

create policy properties_update on properties
  for update using (is_property_member(id));

create policy properties_insert on properties
  for insert with check (owner_id = auth.uid());

-- Policy mẫu cho rooms: dựa vào property_id
create policy rooms_all on rooms
  for all using (is_property_member(property_id));

-- Lưu ý: các bảng còn lại (contracts, invoices, payments...) cần policy
-- join qua rooms.property_id hoặc contracts.room_id -> rooms.property_id.
-- Viết đầy đủ các policy này ở bước triển khai backend, sau khi đã
-- thống nhất luồng Flutter gọi Supabase như thế nào (trực tiếp hay qua
-- edge functions).

-- =========================================================
-- END OF MIGRATION
-- =========================================================
