# Hướng dẫn sử dụng

## Chủ trọ

1. Đăng ký email, xác nhận theo email nếu được yêu cầu rồi đăng nhập. Khi quên
   mật khẩu, nhập email ở trang đăng nhập, chọn Quên mật khẩu, mở email và đặt
   mật khẩu mới. Link hết hạn thì gửi lại; đăng nhập lại sau khi đổi.
2. Tạo nhà trọ, nhập phòng, giá điện/nước và dịch vụ. Chọn đúng nhà ở bộ chuyển
   nhà trước khi thao tác. Ghi chỉ số ban đầu ở tháng trước kỳ thu đầu tiên.
3. Tạo người thuê, hợp đồng, tiền thuê/cọc và ngày hết hạn nếu có. Hạn hợp đồng
   chỉ tạo cảnh báo; cần Kết thúc hợp đồng khi thực tế trả phòng.
4. Trong Hợp đồng, cấp tài khoản người thuê bằng SĐT và mật khẩu. Giao mật khẩu
   riêng cho đúng người. Không gửi mật khẩu qua ảnh chụp công khai. Đặt lại mật
   khẩu hoặc thu hồi quyền khi cần; tài khoản dùng ở nhiều chủ có quy tắc riêng.
5. Mỗi kỳ, nhập chỉ số điện/nước, kiểm tra giá và bấm tạo hóa đơn. Thiếu số/giá hoặc
   chỉ số mới thấp hơn số cũ sẽ không phát hành. Kiểm tra kết quả từng phòng;
   sau mất mạng có thể thử lại cùng kỳ, không tạo hóa đơn trùng.
6. Ghi nhận số tiền thực tế thu ở đúng hóa đơn. Nợ cũ thanh toán tại hóa đơn gốc;
   không thu lại nợ đó ở hóa đơn mới. Tổng kỳ chỉ gồm tiền kỳ đó. Đối chiếu công
   nợ, báo cáo và chứng từ trước khi kết thúc tháng.
7. Thu/hoàn cọc ở hợp đồng. Khi trả phòng, kiểm tra hóa đơn, bàn giao tài sản,
   tiền cọc còn giữ rồi kết thúc hợp đồng. Không xóa khoản thu để che chênh lệch;
   chỉ sửa sai sau khi đối chiếu chứng từ và kiểm tra nhật ký.
8. Vào Yêu cầu người thuê để lọc, xem ảnh, trả lời và cập nhật đang xử lý/đã giải
   quyết. Gia hạn hợp đồng từ tab Hợp đồng khi hai bên đã thống nhất.
9. Tải báo cáo CSV, mở bằng Excel; dùng nút in hóa đơn để in hoặc lưu PDF.

## Người thuê

Đăng nhập bằng SĐT và mật khẩu chủ trọ cấp. Chỉ thấy phòng/hợp đồng được cấp
quyền. Chọn phòng nếu có nhiều hợp đồng. Xem hóa đơn, thanh toán và thông tin
theo thiết lập chủ trọ. Khi quên mật khẩu, liên hệ chủ trọ; nếu tài khoản dùng
ở nhiều chủ, có thể cần quản trị viên xác minh.

Trong mục Hóa đơn, xem lịch sử chỉ số và mức tiêu thụ điện/nước theo tháng (tối
đa 12 kỳ gần nhất). Khi chuyển khoản, mở hóa đơn tương ứng, gửi ảnh biên nhận
và số tiền đã chuyển; khoản thu chỉ được ghi nhận sau khi chủ trọ xác nhận.
Không gửi lại biên nhận đang chờ đối soát. Sau khi yêu cầu hỗ trợ chuyển sang
Đã xử lý, người thuê có thể gửi một đánh giá từ 1 đến 5 sao và góp ý tùy chọn.
Ở bảng so sánh hóa đơn, chọn kỳ để đối chiếu tiền thuê, điện, nước và dịch vụ với
tháng liền trước. Nếu tháng liền trước chưa có hóa đơn, hệ thống sẽ báo chưa đủ
dữ liệu thay vì so với một tháng xa hơn; nợ cũ không được cộng vào chênh lệch.

Gửi yêu cầu bằng cách chọn loại, mô tả rõ tình trạng, chọn tối đa 5 ảnh (mỗi ảnh
tối đa 5 MB), xem trước và gửi. Nếu mạng lỗi, giữ nguyên nội dung và thử lại.
Xem lịch sử để biết trạng thái và phản hồi. Hợp đồng hết quyền sẽ không tiếp tục
truy cập. Chỉ bật thông báo trên thiết bị cá nhân và đăng xuất khi dùng máy chung.

## Khi có sự cố

Không gửi mật khẩu, mã đăng nhập hoặc ảnh giấy tờ cá nhân vào yêu cầu thông thường.
Khi số tiền không đúng, tạm dừng thu và báo người phụ trách; cung cấp mã phòng,
kỳ hóa đơn, thời điểm và thao tác đã làm. Không tự tạo thêm hóa đơn để bù lỗi.
Nếu không thấy ảnh hoặc dữ liệu, kiểm tra mạng và tải lại; liên hệ hỗ trợ nếu vẫn lỗi.

## Chạy bản local

Mở `run_local.bat`, truy cập địa chỉ localhost hiện trong cửa sổ lệnh. Không cần
tên miền hoặc hosting. Backend Supabase vẫn cần các SQL/Edge Functions đúng phiên
bản; bản local không đồng nghĩa với chạy offline. Cấu hình giá điện/nước có kỳ áp
dụng rõ ràng; chọn kỳ đầu tiên cần thu và nhập đủ chỉ số trước khi lập hóa đơn.
