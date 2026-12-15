-- ============================================================
-- Tự động đồng bộ rooms.status theo trạng thái hợp đồng (contracts)
-- ============================================================
-- Vì sao cần: khi tạo hợp đồng mới (status = 'active') cho một phòng,
-- phòng đó phải tự chuyển sang 'occupied'; khi hợp đồng kết thúc
-- (status chuyển thành 'ended'), phòng phải tự chuyển lại 'available'.
-- Nếu không có trigger này, app Flutter phải tự nhớ update cả 2 bảng
-- mỗi lần tạo/kết thúc hợp đồng -> dễ quên, dễ lệch dữ liệu.
--
-- Về quyền: hàm này KHÔNG dùng SECURITY DEFINER (chạy với quyền của
-- người đang thao tác). Điều này AN TOÀN vì RLS của bảng `contracts`
-- (insert/update) đã yêu cầu người thao tác là owner/manager của nhà
-- trọ đó (is_property_manager_or_owner), và chính sách UPDATE của
-- bảng `rooms` cũng chỉ cho owner/manager của nhà trọ đó cập nhật —
-- tức người được phép tạo/kết thúc hợp đồng LUÔN có quyền update
-- phòng tương ứng, nên trigger chạy dưới quyền họ vẫn thành công mà
-- không cần "vượt" RLS.
--
-- Chỉ tự đổi trạng thái phòng khi phòng đang ở đúng trạng thái "chờ
-- đổi" (available -> occupied, occupied -> available), để không ghi
-- đè phòng đang ở trạng thái 'maintenance' (đang sửa) do người dùng
-- chủ động đặt.

create or replace function sync_room_status_from_contract()
returns trigger as $$
begin
  if TG_OP = 'INSERT' then
    if new.status = 'active' then
      update rooms
      set status = 'occupied'
      where id = new.room_id
        and status = 'available';
    end if;
  elsif TG_OP = 'UPDATE' then
    if new.status = 'ended' and old.status = 'active' then
      update rooms
      set status = 'available'
      where id = new.room_id
        and status = 'occupied';
    elsif new.status = 'active' and old.status <> 'active' then
      update rooms
      set status = 'occupied'
      where id = new.room_id
        and status = 'available';
    end if;
  end if;
  return new;
end;
$$ language plpgsql;

drop trigger if exists trg_sync_room_status on contracts;

create trigger trg_sync_room_status
  after insert or update on contracts
  for each row
  execute function sync_room_status_from_contract();
