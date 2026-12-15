import 'user_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Dịch các lỗi phổ biến từ Supabase Auth sang tiếng Việt, dễ hiểu cho
/// người dùng cuối. Supabase trả lỗi bằng tiếng Anh qua `AuthException`;
/// không có mã lỗi ổn định cho mọi trường hợp nên ta so khớp theo nội
/// dung thông điệp (viết thường, bỏ khoảng trắng thừa).
String translateAuthError(Object error) {
  if (error is AuthException) {
    final message = error.message.toLowerCase();

    if (message.contains('invalid login credentials')) {
      return 'Email hoặc mật khẩu không đúng.';
    }
    if (message.contains('email not confirmed')) {
      return 'Email chưa được xác nhận. Vui lòng kiểm tra hộp thư và bấm vào link xác nhận.';
    }
    if (message.contains('user already registered') ||
        message.contains('already registered')) {
      return 'Email này đã được đăng ký. Hãy đăng nhập hoặc dùng "Quên mật khẩu".';
    }
    if (message.contains('password should be at least')) {
      return 'Mật khẩu quá ngắn. Vui lòng đặt mật khẩu dài hơn.';
    }
    if (message.contains('invalid email')) {
      return 'Địa chỉ email không hợp lệ.';
    }
    if (message.contains('rate limit') ||
        message.contains('too many requests')) {
      return 'Bạn thao tác quá nhanh. Vui lòng thử lại sau ít phút.';
    }
    if (message.contains('network')) {
      return 'Lỗi kết nối mạng. Vui lòng kiểm tra Internet và thử lại.';
    }

    // Không khớp mẫu nào đã biết — trả nguyên thông điệp gốc kèm tiền tố,
    // để còn báo cáo/debug được thay vì chỉ hiện "Có lỗi xảy ra".
    return userErrorMessage(error);
  }

  return userErrorMessage(error);
}
