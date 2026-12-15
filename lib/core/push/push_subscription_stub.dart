import 'push_subscription_info.dart';

const bool pushSupported = false;

Future<PushSubscriptionInfo> subscribePush(String vapidPublicKey) {
  throw UnsupportedError(
      'Push notification chỉ hỗ trợ trên bản web ở phiên bản này.');
}
