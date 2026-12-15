import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provider cho SupabaseClient dùng chung toàn app.
///
/// Giả định `Supabase.initialize(...)` đã được gọi trong `main()` trước
/// khi app chạy (xem `main.dart`). Nếu chưa cấu hình URL/key, việc gọi
/// `Supabase.instance.client` sẽ ném lỗi — các màn hình cần dữ liệu thật
/// nên kiểm tra `SupabaseConfig.isConfigured` trước khi phụ thuộc vào
/// provider này.
final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  return Supabase.instance.client;
});
