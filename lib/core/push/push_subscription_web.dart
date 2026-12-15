// Cài đặt THẬT cho web — đăng ký service worker `push-sw.js` (xem
// `web/push-sw.js`), xin quyền hiện thông báo, rồi đăng ký nhận Web
// Push qua `PushManager` của trình duyệt (chuẩn VAPID). Dùng
// `package:web`.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'push_subscription_info.dart';

const bool pushSupported = true;

/// [vapidPublicKey] là khóa CÔNG KHAI dạng base64url (không padding),
/// giống dạng do `web-push generate-vapid-keys` sinh ra — AN TOÀN để
/// đưa vào code Flutter (khác với khóa RIÊNG TƯ chỉ được đặt làm
/// secret của Edge Function, không bao giờ đưa vào đây).
///
/// Ném lỗi nếu trình duyệt không hỗ trợ Service Worker/Push, hoặc
/// người dùng từ chối quyền thông báo — nơi gọi tự bắt lỗi và hiện
/// thông báo phù hợp.
Future<PushSubscriptionInfo> subscribePush(String vapidPublicKey) async {
  final hasServiceWorker =
      (web.window.navigator as JSObject).has('serviceWorker');
  if (!hasServiceWorker) {
    throw UnsupportedError('Trình duyệt này không hỗ trợ Service Worker.');
  }
  final serviceWorker = web.window.navigator.serviceWorker;

  final permission = (await web.Notification.requestPermission().toDart).toDart;
  if (permission != 'granted') {
    throw StateError('Bạn chưa cho phép hiện thông báo trong trình duyệt.');
  }

  await serviceWorker.register('push-sw.js'.toJS).toDart;
  final registration = await serviceWorker.ready.toDart;
  final pushManager = registration.pushManager;

  final existing = await pushManager.getSubscription().toDart;
  final activeSubscription = existing ??
      await pushManager
          .subscribe(web.PushSubscriptionOptionsInit(
            userVisibleOnly: true,
            applicationServerKey: _base64UrlToBytes(vapidPublicKey).toJS,
          ))
          .toDart;

  final p256dhBuffer = activeSubscription.getKey('p256dh');
  final authBuffer = activeSubscription.getKey('auth');
  if (p256dhBuffer == null || authBuffer == null) {
    throw StateError('Không lấy được khóa đăng ký push từ trình duyệt.');
  }

  return PushSubscriptionInfo(
    endpoint: activeSubscription.endpoint,
    p256dh: _bytesToBase64Url(p256dhBuffer.toDart.asUint8List()),
    authKey: _bytesToBase64Url(authBuffer.toDart.asUint8List()),
  );
}

/// `dart:convert`'s `base64Url.decode` yêu cầu độ dài chia hết cho 4
/// (có padding `=`) — khóa VAPID thường KHÔNG có padding, nên tự
/// thêm `=` cho đủ trước khi decode.
Uint8List _base64UrlToBytes(String value) {
  final padded = value.padRight((value.length + 3) ~/ 4 * 4, '=');
  return base64Url.decode(padded);
}

String _bytesToBase64Url(Uint8List bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');
