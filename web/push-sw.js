// Service worker RIÊNG cho Web Push (VAPID) — tách khỏi service
// worker Flutter mặc định (flutter_service_worker.js, do `flutter
// build web` tự sinh ra để cache app) vì 2 việc khác nhau. Trình
// duyệt cho đăng ký NHIỀU service worker cùng lúc ở các scope khác
// nhau, nên file này đăng ký ở scope mặc định '/', chỉ lắng nghe sự
// kiện 'push' — không đụng tới việc cache của Flutter.
//
// Đăng ký từ Dart qua `window.navigator.serviceWorker.register('push-sw.js')`
// — xem `lib/core/push/push_subscription_helper.dart`.

self.addEventListener('push', function (event) {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    data = { title: 'Thông báo', body: event.data ? event.data.text() : '' };
  }

  // Dự án hiện CHƯA có file icon trong web/ (manifest.json để
  // icons: []) — không set icon mặc định cứng để tránh ảnh vỡ; nếu
  // sau này có icon, truyền `icon` trong payload lúc gửi push.
  const title = data.title || 'Nhắc nợ';
  const options = {
    body: data.body || '',
    icon: data.icon,
    data: { url: data.url || '/' },
  };

  event.waitUntil(self.registration.showNotification(title, options));
});

// Bấm vào thông báo thì mở (hoặc focus) tab của app.
self.addEventListener('notificationclick', function (event) {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || '/';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        if (client.url.includes(url) && 'focus' in client) return client.focus();
      }
      if (self.clients.openWindow) return self.clients.openWindow(url);
    }),
  );
});
