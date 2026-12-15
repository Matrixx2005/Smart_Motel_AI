/// Kết quả đăng ký Web Push của trình duyệt hiện tại — đủ thông tin
/// để lưu vào bảng `push_subscriptions` (xem
/// `database/debt_notifications.sql`) và để Edge Function
/// `send-debt-push` gửi push tới đúng trình duyệt này sau.
class PushSubscriptionInfo {
  const PushSubscriptionInfo({
    required this.endpoint,
    required this.p256dh,
    required this.authKey,
  });

  final String endpoint;
  final String p256dh;
  final String authKey;
}
