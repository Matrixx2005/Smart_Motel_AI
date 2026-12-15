/// Định dạng số tiền kiểu Việt Nam: chèn dấu "." mỗi 3 chữ số, thêm
/// hậu tố "đ". Ví dụ: `formatCurrency(1500000)` → `"1.500.000đ"`.
///
/// Dùng chung cho mọi màn hình hiển thị tiền (phòng, hợp đồng, hóa
/// đơn, dashboard, báo cáo...) — trước đây mỗi trang tự viết lại hàm
/// này, gộp về một chỗ để chỉ cần sửa một nơi nếu sau này đổi định
/// dạng (ví dụ thêm đơn vị "VNĐ" hoặc đổi dấu phân cách).
String formatCurrency(int value) {
  final isNegative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromEnd = digits.length - i;
    buffer.write(digits[i]);
    if (posFromEnd > 1 && posFromEnd % 3 == 1) buffer.write('.');
  }
  return '${isNegative ? '-' : ''}$bufferđ';
}
