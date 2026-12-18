# Mở khóa và sửa chỉ số đã lập hóa đơn

File: `database/meter_corrections.sql`. Chạy sau `meter_start_readings.sql`.
Chạy lại nhiều lần vẫn an toàn.

## Tính năng

- Chỉ **chủ trọ (owner)** được mở khóa chỉ số điện/nước đã dùng trong hóa đơn
  phát hành. Quản lý và nhân viên vẫn bị khóa như trước.
- Phải ghi lý do. Bước xem trước cho thấy hóa đơn nào đổi bao nhiêu; xem trước
  không lưu gì.
- Khi lưu, trong một transaction:
  - cập nhật chỉ số (số đầu bằng số cuối kỳ trước thì giữ chế độ tự nối);
  - tính lại dòng tiền điện/nước của hóa đơn kỳ đó, và của hóa đơn kỳ sau nếu
    số đầu kỳ sau lấy từ số cuối này;
  - đơn giá giữ nguyên như lúc lập hóa đơn; tổng và trạng thái hóa đơn tự cập
    nhật (đã trả đủ mà tăng tiền thì chuyển "Đã trả một phần");
  - ghi nhật ký vào `meter_corrections`; thay đổi hóa đơn vẫn vào `audit_logs`.
- Từ chối nếu tổng mới thấp hơn số tiền đã thu. Khoản thu không bị sửa.
- Hóa đơn đã hủy (void) không bị tính lại.

## Hàm mới

| Hàm | Ai gọi | Việc |
|---|---|---|
| `correct_meter_reading(room, type, period, end, start, reason, apply)` | owner | Xem trước (`apply = false`) hoặc lưu |
| `meter_correction_history(room, type)` | thành viên | 50 lần sửa gần nhất |

`guard_meter_reading` được thay bằng bản có thêm một ngoại lệ: chỉ khi chính
`correct_meter_reading` đang chạy thì bỏ qua khóa hóa đơn. Các kiểm tra thứ tự
tháng trước/tháng sau và số không âm vẫn áp dụng.

## Kiểm tra sau khi chạy

```sql
select to_regprocedure('public.correct_meter_reading(uuid,meter_type,date,numeric,numeric,text,boolean)') as sua_chi_so,
       to_regprocedure('public.meter_correction_history(uuid,meter_type)') as lich_su,
       to_regclass('public.meter_corrections') as bang_nhat_ky;
```

Cả ba cột phải khác `null`.

## Sửa trực tiếp trên bảng nhập (`meter_entry_edits.sql`)

Chạy sau `meter_corrections.sql`.

- Số đầu và số cuối của mọi tháng đã lưu đều sửa được ngay trên bảng nhập.
  Số cuối tháng trước vẫn tự thành số đầu tháng sau; sửa số đầu thì lưu thành
  số đầu nhập tay, đặt lại bằng số cuối tháng trước thì quay về tự nối.
- Sửa số đã lưu phải ghi lý do; mỗi lần sửa vào nhật ký và dòng hiện nhãn
  "Đã chỉnh sửa" (di chuột để xem lý do, người sửa, ngày sửa).
- Mọi thành viên được sửa chỉ số chưa dùng trong hóa đơn. Chỉ số đã dùng trong
  hóa đơn phát hành (kỳ đó, hoặc kỳ sau lấy số đầu từ số này) chỉ chủ trọ sửa
  được; app hỏi xác nhận và các hóa đơn đó được tính lại.
- `meter_entry_sheet` trả thêm `correction_count` và `last_correction`.

Kiểm tra: `select position('correction_count' in pg_get_functiondef('public.meter_entry_sheet(uuid,date)'::regprocedure)) > 0;` phải là `true`.
