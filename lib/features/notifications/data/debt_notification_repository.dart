import 'package:supabase_flutter/supabase_flutter.dart';

/// Gọi 2 Edge Function `send-debt-sms`/`send-debt-push`
/// (`supabase/functions/`) để gửi THẬT thông báo nợ cho người thuê
/// qua SMS (eSMS.vn) hoặc Push trình duyệt (Web Push/VAPID). KHÔNG
/// insert/update bảng nào trực tiếp từ client — 2 Edge Function tự
/// xác thực quyền owner/manager rồi tự tính công nợ bằng service
/// role, tránh lộ logic/khóa bí mật (ApiKey eSMS, VAPID private key)
/// ra phía client.
///
/// CẦN deploy 2 Edge Function bằng Supabase CLI trước khi dùng được —
/// xem `database/debt_notifications.sql` + README mục 34. Nếu chưa
/// deploy, lời gọi dưới đây sẽ lỗi (404/account chưa có function) —
/// bắt lỗi và báo rõ cho chủ trọ biết thay vì lỗi khó hiểu.
class DebtNotificationRepository {
  DebtNotificationRepository(this._client);

  final SupabaseClient _client;

  /// Trả về `{sent, failed, skipped_no_phone, total_debtors}` nếu
  /// thành công — ném lỗi nếu Edge Function trả lỗi hoặc chưa deploy.
  Future<Map<String, dynamic>> sendDebtSms(String propertyId) async {
    final response = await _client.functions.invoke(
      'send-debt-sms',
      body: {'property_id': propertyId},
    );
    final data = response.data;
    if (data is Map && data['error'] != null) {
      throw Exception(data['error'] as String);
    }
    return Map<String, dynamic>.from(data as Map);
  }

  /// Trả về `{sent, failed, total_debtors}` nếu thành công.
  Future<Map<String, dynamic>> sendDebtPush(String propertyId) async {
    final response = await _client.functions.invoke(
      'send-debt-push',
      body: {'property_id': propertyId},
    );
    final data = response.data;
    if (data is Map && data['error'] != null) {
      throw Exception(data['error'] as String);
    }
    return Map<String, dynamic>.from(data as Map);
  }
}
