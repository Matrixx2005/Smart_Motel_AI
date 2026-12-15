// Cài đặt THẬT cho nền tảng web — chỉ được import khi build chạy trong trình
// duyệt (xem lựa chọn import có điều kiện trong `property_selection_storage.dart`).
import 'package:web/web.dart' as web;

const _storageKey = 'quan_li_nha_tro.selected_property_id';

/// Đọc ID nhà trọ đã chọn lần trước (nếu có) từ `localStorage` của trình duyệt.
String? readSelectedPropertyId() {
  try {
    final value = web.window.localStorage.getItem(_storageKey);
    return (value == null || value.isEmpty) ? null : value;
  } catch (_) {
    return null;
  }
}

void writeSelectedPropertyId(String? propertyId) {
  try {
    if (propertyId == null) {
      web.window.localStorage.removeItem(_storageKey);
    } else {
      web.window.localStorage.setItem(_storageKey, propertyId);
    }
  } catch (_) {
    // Chế độ ẩn danh có thể chặn localStorage — chỉ ảnh hưởng việc nhớ lựa chọn.
  }
}
