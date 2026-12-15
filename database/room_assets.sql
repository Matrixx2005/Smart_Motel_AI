-- Tính năng "Tài sản phòng": kiểm kê tài sản/nội thất của từng phòng
-- (giường, tủ lạnh, máy lạnh, bếp...) để chủ nhà trọ theo dõi tình
-- trạng, giá trị, và biên bản giao nhận khi người thuê dọn vào/ra.

create type room_asset_condition as enum ('new', 'good', 'worn', 'damaged', 'missing');

create table room_assets (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  name text not null check (char_length(trim(name)) > 0),
  quantity integer not null default 1 check (quantity > 0),
  -- Giá trị ước tính lúc kiểm kê — dùng để tính đền bù nếu hư hỏng/mất
  -- khi kết thúc hợp đồng. Không bắt buộc.
  estimated_value bigint check (estimated_value is null or estimated_value >= 0),
  condition room_asset_condition not null default 'good',
  notes text,
  created_by uuid references users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index room_assets_room_idx on room_assets (room_id);

create trigger trg_room_assets_updated_at
  before update on room_assets
  for each row execute function set_updated_at();

alter table room_assets enable row level security;

create policy room_assets_select on room_assets
  for select using (
    exists (select 1 from rooms r where r.id = room_assets.room_id and is_property_member(r.property_id))
  );

-- Giống rooms/contracts: chỉ owner/manager mới sửa được tài sản — nhân
-- viên chỉ xem để biết phòng có gì, không tự thêm/xóa/đổi tình trạng.
create policy room_assets_insert on room_assets
  for insert with check (
    exists (select 1 from rooms r where r.id = room_assets.room_id and is_property_manager_or_owner(r.property_id))
  );

create policy room_assets_update on room_assets
  for update using (
    exists (select 1 from rooms r where r.id = room_assets.room_id and is_property_manager_or_owner(r.property_id))
  );

create policy room_assets_delete on room_assets
  for delete using (
    exists (select 1 from rooms r where r.id = room_assets.room_id and is_property_manager_or_owner(r.property_id))
  );

grant select, insert, update, delete on room_assets to authenticated;
