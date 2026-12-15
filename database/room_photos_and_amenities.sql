-- =========================================================
-- TIỆN NGHI + HÌNH ẢNH PHÒNG
-- Chạy SAU KHI đã có rls_policies_part2.sql (cần is_property_member,
-- is_property_manager_or_owner, get_room_property).
--
-- Mục tiêu: chủ trọ chụp/tải ảnh phòng lên TRƯỚC khi giao phòng, để
-- người thuê xem được tình trạng phòng thật lúc nhận. Hiện app chưa
-- có "cổng người thuê" (tenant portal — mục 1 phân quyền trong roadmap,
-- chưa xây), nên ảnh được lưu + hiển thị ngay cho chủ trọ xem lại; khi
-- cổng người thuê được xây, chỉ cần thêm policy SELECT công khai hoặc
-- theo hợp đồng, không cần đổi lại cấu trúc bảng này.
-- =========================================================

-- 1. Tiện nghi: lưu dạng text[] trên rooms (đủ cho danh sách tiện
--    nghi cố định ở Flutter — xem commonRoomAmenities trong
--    lib/features/rooms/domain/room.dart — không cần bảng tra cứu
--    riêng cho quy mô một nhà trọ).
alter table rooms add column if not exists amenities text[] not null default '{}';

-- 2. Metadata ảnh phòng — file ảnh thật nằm trong Storage bucket
--    'room-photos', bảng này chỉ lưu đường dẫn + thứ tự hiển thị.
create table if not exists room_photos (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  storage_path text not null,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists room_photos_room_id_idx on room_photos(room_id);

alter table room_photos enable row level security;

drop policy if exists room_photos_select on room_photos;
create policy room_photos_select on room_photos
  for select using (is_property_member(get_room_property(room_id)));

drop policy if exists room_photos_insert on room_photos;
create policy room_photos_insert on room_photos
  for insert with check (is_property_manager_or_owner(get_room_property(room_id)));

drop policy if exists room_photos_update on room_photos;
create policy room_photos_update on room_photos
  for update using (is_property_manager_or_owner(get_room_property(room_id)));

drop policy if exists room_photos_delete on room_photos;
create policy room_photos_delete on room_photos
  for delete using (is_property_manager_or_owner(get_room_property(room_id)));

-- 3. Storage bucket RIÊNG TƯ (không public) — ảnh chỉ xem được qua
--    signed URL có hạn (tạo lúc hiển thị), khớp với mô hình RLS-first
--    của toàn app. Giới hạn 5MB/ảnh, chỉ nhận ảnh JPEG/PNG/WEBP.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'room-photos', 'room-photos', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Đường dẫn file quy ước: "{room_id}/{timestamp}.{ext}" — hàm dưới
-- đây tách room_id từ tên thư mục đầu tiên và ép kiểu an toàn (trả về
-- NULL thay vì lỗi nếu tên file không đúng quy ước, để không làm vỡ
-- các policy khác đang chạy chung trên storage.objects).
create or replace function room_photo_room_id(path text)
returns uuid as $$
begin
  return ((storage.foldername(path))[1])::uuid;
exception when others then
  return null;
end;
$$ language plpgsql stable;

drop policy if exists room_photos_storage_select on storage.objects;
create policy room_photos_storage_select on storage.objects
  for select using (
    bucket_id = 'room-photos'
    and is_property_member(get_room_property(room_photo_room_id(name)))
  );

drop policy if exists room_photos_storage_insert on storage.objects;
create policy room_photos_storage_insert on storage.objects
  for insert with check (
    bucket_id = 'room-photos'
    and is_property_manager_or_owner(get_room_property(room_photo_room_id(name)))
  );

drop policy if exists room_photos_storage_delete on storage.objects;
create policy room_photos_storage_delete on storage.objects
  for delete using (
    bucket_id = 'room-photos'
    and is_property_manager_or_owner(get_room_property(room_photo_room_id(name)))
  );

-- =========================================================
-- END
-- =========================================================
