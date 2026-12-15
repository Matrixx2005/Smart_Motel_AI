import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/push/push_subscription_info.dart';

/// Lưu đăng ký Web Push của CHỦ TRỌ/QUẢN LÝ vào bảng
/// `push_subscriptions` (cột `property_id`) — RLS cho phép
/// owner/manager tự insert/delete đăng ký của nhà trọ mình (xem
/// `database/debt_notifications.sql`). Đăng ký của NGƯỜI THUÊ đi qua
/// RPC `tenant_portal_subscribe_push` ở `TenantPortalRepository`
/// (anon không có quyền insert trực tiếp), không nằm ở đây.
class PushSubscriptionRepository {
  PushSubscriptionRepository(this._client);

  final SupabaseClient _client;

  Future<void> subscribeForProperty({
    required String propertyId,
    required PushSubscriptionInfo info,
  }) async {
    // Ghi rõ `contract_id: null` để nếu endpoint này trước đó từng
    // đăng ký cho một hợp đồng (trường hợp hiếm, cùng trình duyệt
    // dùng cho cả /tra-cuu và trang chủ trọ), upsert chuyển nó thành
    // đăng ký của nhà trọ — không vi phạm ràng buộc CHỈ MỘT trong 2
    // cột được set.
    await _client.from('push_subscriptions').upsert(
      {
        'property_id': propertyId,
        'contract_id': null,
        'endpoint': info.endpoint,
        'p256dh': info.p256dh,
        'auth_key': info.authKey,
      },
      onConflict: 'endpoint',
    );
  }
}
