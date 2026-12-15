import 'package:supabase_flutter/supabase_flutter.dart';

/// Bọc toàn bộ thao tác Supabase Auth ở một nơi, để các widget không gọi
/// trực tiếp `Supabase.instance.client.auth` rải rác khắp nơi — sau này
/// đổi cách đăng nhập (thêm OAuth, đổi backend...) chỉ cần sửa ở đây.
class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;

  /// Người dùng hiện tại, null nếu chưa đăng nhập.
  User? get currentUser => _client.auth.currentUser;

  /// Có phiên đăng nhập hợp lệ hay không (dùng cho router guard).
  bool get isSignedIn => _client.auth.currentSession != null;

  /// Stream phát ra mỗi khi trạng thái đăng nhập thay đổi (đăng nhập,
  /// đăng xuất, token được làm mới). Router lắng nghe stream này để tự
  /// chuyển trang.
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// Đăng nhập bằng email + mật khẩu.
  ///
  /// Ném [AuthException] nếu sai thông tin hoặc tài khoản chưa xác nhận
  /// email — nơi gọi hàm này cần bắt lỗi để hiển thị thông báo phù hợp.
  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  /// Đăng ký tài khoản mới. `fullName` được lưu vào `user_metadata`,
  /// trigger `handle_new_auth_user` ở database sẽ tự tạo bản ghi tương
  /// ứng trong bảng `users` (xem `database/rls_policies_part2.sql`).
  ///
  /// Trả về `true` nếu tài khoản cần xác nhận email trước khi đăng nhập
  /// được (project đang bật "Confirm email"), `false` nếu đã đăng nhập
  /// luôn (trường hợp tắt xác nhận email).
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await _client.auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: _redirectUrl('/login'),
      data: {'full_name': fullName},
    );

    // Khi project yêu cầu xác nhận email, signUp thành công nhưng chưa
    // có session (session == null) — người dùng phải bấm link trong
    // email trước khi đăng nhập được.
    return response.session == null;
  }

  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  Future<void> signInWithPhone(
      {required String phone, required String password}) async {
    await _client.auth.signInWithPassword(phone: phone, password: password);
  }

  Future<void> linkTenantEmail(String email) async {
    await _client.auth.updateUser(UserAttributes(email: email),
        emailRedirectTo: _redirectUrl('/tra-cuu'));
  }

  /// Gửi email đặt lại mật khẩu.
  Future<void> sendPasswordResetEmail(String email) async {
    await _client.auth.resetPasswordForEmail(email,
        redirectTo: _redirectUrl('/reset-password'));
  }

  Future<void> updatePassword(String password) async {
    if (!isSignedIn) {
      throw const AuthException(
          'Liên kết khôi phục đã hết hạn. Hãy gửi lại email.');
    }
    if (password.length < 8) {
      throw const AuthException('Mật khẩu phải có ít nhất 8 ký tự.');
    }
    await _client.auth.updateUser(UserAttributes(password: password));
  }

  static String? _redirectUrl(String path) {
    final base = Uri.base;
    if (base.scheme != 'http' && base.scheme != 'https') return null;
    return base.replace(query: '', fragment: path).toString();
  }
}
