import 'package:supabase_flutter/supabase_flutter.dart';

const _defaultError = 'Chưa thể hoàn tất thao tác. Vui lòng thử lại.';
final _technicalDetails = RegExp(
  r'exception|pgrst\d*|schema|backend|supabase|\brpc\b|edge function|migration|database|sql editor|\.sql\b|constraint|sqlstate|\bjsonb?\b|\bjwt\b|\btoken\b|stack trace|\bnull\b|public\.|\b(select|insert|update|delete)\s|api[_ -]?key|service[_ -]?role|https?://|[a-z]+_[a-z]+',
  caseSensitive: false,
);
final _businessStart = RegExp(
  r'^(Mất|Số lượng|Mẫu|Loại|Kích thước|Tệp|Thiếu|Nhà|Mô tả|Bắt buộc|Thông tin|Tài khoản|Chọn|Không|Bạn|Vui lòng|Phòng|Hợp đồng|Số tiền|Tiền|Ngày|Chỉ số|Đơn giá|Giá|Người thuê|Nội dung|Mỗi|Chỉ|Ảnh|Tối đa|Dịch vụ|Mã|Chưa|Đã|Kỳ|Cần|Mật khẩu|Email|Địa chỉ|Liên kết|Tên|Có người|Yêu cầu|Thời gian|Dữ liệu|SĐT|Phiên|Đăng nhập|Hợp|Hệ thống|Người|Số điện thoại)',
);

/// Only known, localized business feedback may reach user-facing widgets.
/// Raw service messages, implementation details and stack traces stay out of UI.
String userErrorMessage(Object? error, {String fallback = _defaultError}) {
  if (error is PostgrestException) {
    if (error.code == '42501') {
      return 'Bạn không có quyền thực hiện thao tác này.';
    }
    if (error.code == '23505') {
      if (error.message.contains('one_active_contract_per_room')) {
        return 'Phòng này đã có hợp đồng còn hiệu lực. Hãy kiểm tra lại.';
      }
      return 'Thông tin này đã tồn tại. Vui lòng kiểm tra lại.';
    }
    if (error.code == '23503') {
      return 'Thông tin đang được sử dụng nên chưa thể thay đổi.';
    }
    if (error.code != 'P0001') return fallback;
  }
  if (error is FunctionException) {
    if (error.status == 401) {
      return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
    }
    final details = error.details;
    if (details is Map && details['error'] is String) {
      final specific = userErrorMessage(details['error'], fallback: '');
      if (specific.isNotEmpty) return specific;
    }
    if (error.status == 403) {
      return 'Bạn không có quyền thực hiện thao tác này.';
    }
    return fallback;
  }
  String message;
  if (error is String) {
    message = error;
  } else {
    try {
      message = (error as dynamic).message as String;
    } catch (_) {
      return fallback;
    }
  }
  message = message.trim();
  if (message.isEmpty ||
      message.length > 320 ||
      message.contains('\n') ||
      _technicalDetails.hasMatch(message) ||
      !_businessStart.hasMatch(message) ||
      !RegExp(r'[À-ỹĐđ]').hasMatch(message)) {
    return fallback;
  }
  return message;
}
