import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/notifications/application/in_app_notification_providers.dart';
import 'package:quan_li_nha_tro/features/notifications/presentation/notification_center.dart';
import 'package:quan_li_nha_tro/features/chat/data/chat_repository.dart';
import 'tenant_chat_widgets_test.dart' show FakeChat;

const scope = (propertyId: 'house', contractId: null);
const user = User(
    id: 'owner',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01');

class FakeNotifications extends InAppNotificationRepository {
  FakeNotifications()
      : super(SupabaseClient('https://example.invalid', 'key',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool fail = false;
  final read = <String>{};
  final scopes = <NotificationScope>[];
  @override
  Future<NotificationFeed> load(NotificationScope scope) async {
    scopes.add(scope);
    if (fail) throw StateError('INTERNAL_BACKEND_SECRET');
    return NotificationFeed([
      AppNotice({
        'id': 'chat:contract:1',
        'title': 'Tin nhắn chưa đọc',
        'body': 'Phòng 101 · Nội dung tin nhắn của người thuê cần xem và xử lý',
        'kind': 'chat',
        'target_id': 'contract',
        'contract_id': 'contract',
        'created_at': '2026-11-19T09:00:00Z',
        'is_read': read.contains('chat:contract:1'),
      }),
    ], read.isEmpty ? 1 : 0);
  }

  @override
  Future<void> markRead(NotificationScope scope, {String? id}) async {
    scopes.add(scope);
    if (fail) throw StateError('INTERNAL_BACKEND_SECRET');
    read.add(id ?? 'chat:contract:1');
  }
}

void main() {
  Future<void> open(WidgetTester tester, FakeNotifications fake,
      {bool bell = false}) async {
    tester.view.physicalSize = const Size(360, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(user),
          inAppNotificationRepositoryProvider.overrideWithValue(fake),
          chatRepositoryProvider.overrideWithValue(FakeChat()),
        ],
        child: MaterialApp(
            home: bell
                ? const Scaffold(body: NotificationBell(scope: scope))
                : const NotificationCenter(scope: scope))));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'bell count and read state update without revealing backend errors',
      (tester) async {
    final fake = FakeNotifications();
    await open(tester, fake, bell: true);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(find.text('1 thông báo chưa đọc'), findsOneWidget);
    await tester.tap(find.text('Đánh dấu tất cả đã đọc'));
    await tester.pumpAndSettle();
    expect(find.text('0 thông báo chưa đọc'), findsOneWidget);
    await tester.tap(find.text('Chưa đọc'));
    await tester.pumpAndSettle();
    expect(find.text('Không có thông báo nào.'), findsOneWidget);
    expect(fake.scopes.every((s) => s == scope), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('notification opens the exact contract chat and becomes read',
      (tester) async {
    final fake = FakeNotifications();
    await open(tester, fake);
    await tester.tap(find.text('Tin nhắn chưa đọc'));
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(fake.read, contains('chat:contract:1'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed notification load shows retry and recovers',
      (tester) async {
    final fake = FakeNotifications()..fail = true;
    await open(tester, fake);
    expect(find.textContaining('INTERNAL_BACKEND_SECRET'), findsNothing);
    expect(find.text('Chưa tải được thông báo. Vui lòng thử lại.'),
        findsOneWidget);
    fake.fail = false;
    await tester.tap(find.text('Tải lại'));
    await tester.pumpAndSettle();
    expect(find.text('1 thông báo chưa đọc'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
