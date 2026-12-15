import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/chat/application/chat_unread_providers.dart';
import 'package:quan_li_nha_tro/features/chat/data/chat_repository.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';

User _user(String id) => User(
    id: id,
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-01-01');

class UnreadFake extends ChatRepository {
  UnreadFake()
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  Future<int> response = Future.value(3);
  @override
  Future<int> unread({String? contractId, String? propertyId}) => response;
}

void main() {
  test('unread counts reset across account changes and permission errors',
      () async {
    final session = StateProvider<User?>((ref) => _user('first-owner'));
    final repository = UnreadFake();
    final container = ProviderContainer(overrides: [
      currentUserProvider.overrideWith((ref) => ref.watch(session)),
      currentPropertyProvider.overrideWithValue(Property.fromJson({
        'id': 'p',
        'name': 'Nhà thử',
        'owner_id': 'first-owner',
        'default_billing_day': 1,
        'default_due_day': 10,
        'currency': 'VND',
        'created_at': '2026-01-01',
        'water_billing_method': 'per_m3',
      })),
      chatRepositoryProvider.overrideWithValue(repository),
    ]);
    addTearDown(container.dispose);
    container.listen(newChatUnreadCountProvider, (_, __) {});
    await container.read(propertyChatUnreadProvider('p').future);
    expect(container.read(newChatUnreadCountProvider), 3);

    final nextAccount = Completer<int>();
    repository.response = nextAccount.future;
    container.read(session.notifier).state = _user('second-owner');
    await Future<void>.delayed(Duration.zero);
    expect(container.read(newChatUnreadCountProvider), isNull);
    nextAccount.complete(1);
    await container.read(propertyChatUnreadProvider('p').future);
    expect(container.read(newChatUnreadCountProvider), 1);

    final denied = Completer<int>();
    repository.response = denied.future;
    container.invalidate(propertyChatUnreadProvider('p'));
    final result = container.read(propertyChatUnreadProvider('p').future);
    denied.completeError(
        const PostgrestException(message: 'Permission denied', code: '42501'));
    await expectLater(result, throwsA(isA<PostgrestException>()));
    expect(container.read(newChatUnreadCountProvider), isNull);
  });
}
