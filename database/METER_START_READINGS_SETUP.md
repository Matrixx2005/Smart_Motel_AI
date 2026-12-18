# Số đầu kỳ điện nước và thống kê

Chạy toàn bộ `meter_start_readings.sql` trong Supabase SQL Editor (có transaction, chạy lại được), rồi tải lại ứng dụng bằng Ctrl+F5.

Kiểm tra:

```sql
select to_regprocedure('public.meter_entry_sheet(uuid,date)') as bang_nhap,
       to_regprocedure('public.meter_usage_report(uuid,date,date)') as thong_ke,
       (select count(*) from information_schema.columns
         where table_name='meter_readings' and column_name='start_value') as cot_so_dau;
```

Thay đổi:

- Số đầu kỳ = số cuối của lần ghi gần nhất trước đó (không bắt buộc đúng tháng liền trước). Bỏ sót một tháng không còn chặn lập hóa đơn.
- Phòng mới (chưa có lần ghi nào) hoặc thay đồng hồ: nhập số đầu tay trong màn hình nhập; số này được lưu ở cột `meter_readings.start_value`.
- Trang Điện nước & Hóa đơn tách tab Điện và tab Nước; mỗi phòng hiện số đầu, ô số cuối, tiêu thụ và thành tiền tạm tính; lưu nhiều phòng một lần bằng "Lưu tất cả". Enter chuyển sang phòng kế tiếp.
- Tab Thống kê: tổng cả trọ theo tháng, bảng từng phòng theo tháng, bảng chốt tháng (số đầu, số cuối, thành tiền) và xuất CSV.
- Chỉ số của kỳ đã phát hành hóa đơn vẫn bị khóa như trước.
