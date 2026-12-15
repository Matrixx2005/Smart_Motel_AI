import 'dart:async';

import 'package:flutter/foundation.dart';

/// Chuyển một Stream thành Listenable để GoRouter dùng làm
/// `refreshListenable`. GoRouter chỉ chạy lại `redirect` khi
/// listenable này gọi `notifyListeners()` — nếu không có lớp này, router
/// sẽ không biết khi nào người dùng vừa đăng nhập/đăng xuất, vì những sự
/// kiện đó không đến từ việc đổi route.
///
/// Đây là pattern tiêu chuẩn được chính tài liệu go_router khuyến nghị
/// khi kết hợp với một auth stream (ví dụ Supabase `onAuthStateChange`).
class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.asBroadcastStream().listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
