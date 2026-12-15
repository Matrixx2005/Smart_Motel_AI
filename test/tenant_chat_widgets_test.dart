import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/chat/data/chat_repository.dart';
import 'package:quan_li_nha_tro/features/chat/presentation/chat_thread_page.dart';

class FakeChat extends ChatRepository {
  FakeChat()
      : super(SupabaseClient('https://example.invalid', 'test',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool failSend = true, revoked = false;
  final attempts = <String>[];
  int unreadCount = 1;
  @override
  Future<int> unread({String? contractId, String? propertyId}) async =>
      unreadCount;
  final messages = <Map<String, dynamic>>[
    {
      'seq': 1,
      'sender_id': 'owner',
      'sender_name': 'Chủ nhà',
      'sender_role': 'management',
      'body': 'Chào bạn',
      'created_at': '2026-11-19T00:00:00Z',
    }
  ];
  @override
  Future<Map<String, dynamic>> history(String contractId,
      {int? before, int? after}) async {
    if (revoked) {
      throw const PostgrestException(
          code: 'P0001',
          message: 'Bạn không còn quyền truy cập cuộc trò chuyện này.');
    }
    return {
      'can_send': true,
      'has_older': false,
      'messages': messages
          .where((m) => after == null || (m['seq'] as int) > after)
          .toList(),
    };
  }

  @override
  Future<Map<String, dynamic>> send(
      String contractId, String clientId, String body) async {
    attempts.add(clientId);
    if (failSend) throw const FormatException('Network failed');
    final message = {
      'seq': messages.length + 1,
      'sender_id': 'tenant',
      'sender_name': 'Bình',
      'sender_role': 'tenant',
      'body': body,
      'created_at': '2026-11-19T01:00:00Z',
    };
    messages.add(message);
    return message;
  }

  @override
  Future<void> markRead(String contractId, int lastSeq) async {
    unreadCount = 0;
  }
}

void main() {
  testWidgets(
      'mobile chat preserves draft and retry identity, then hides revoked history',
      (tester) async {
    tester.view.physicalSize = const Size(390, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeChat();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(fake),
        currentUserProvider.overrideWithValue(const User(
          id: 'tenant',
          appMetadata: {'tenant_account': true},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01',
        )),
      ],
      child: const MaterialApp(
          home: ChatThreadPage(contractId: 'contract', title: 'Phòng 101')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Nước đang bị rò');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nước đang bị rò');
    fake.failSend = false;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(fake.attempts.length, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Nước đang bị rò\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.attempts.length, 2);
    expect(fake.attempts[0], fake.attempts[1]);
    expect(find.text('Nước đang bị rò'), findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
    fake.revoked = true;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn'), findsNothing);
    expect(find.text('Nước đang bị rò'), findsNothing);
    expect(find.textContaining('không còn quyền'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
