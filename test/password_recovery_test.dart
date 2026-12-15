import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/auth/data/auth_repository.dart';
import 'package:quan_li_nha_tro/features/auth/presentation/reset_password_page.dart';

class RecoveryFake extends AuthRepository {
  RecoveryFake()
      : super(SupabaseClient('https://example.invalid', 'test-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool signedIn = true, failUpdate = false, failSignOut = false;
  String? saved;
  int updates = 0;
  @override
  bool get isSignedIn => signedIn;
  @override
  Future<void> updatePassword(String password) async {
    updates++;
    if (failUpdate) throw const AuthException('Password update failed');
    saved = password;
  }

  @override
  Future<void> signOut() async {
    if (failSignOut) throw const AuthException('Network failure');
    signedIn = false;
  }
}

void main() {
  Future<void> open(WidgetTester tester, RecoveryFake fake) async {
    final router = GoRouter(initialLocation: '/reset-password', routes: [
      GoRoute(
          path: '/reset-password',
          builder: (_, __) => const ResetPasswordPage()),
      GoRoute(
          path: '/login',
          builder: (_, __) => const Scaffold(body: Text('Login destination'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
  }

  testWidgets('expired recovery link cannot submit a password', (tester) async {
    final fake = RecoveryFake()..signedIn = false;
    await open(tester, fake);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.textContaining('Liên kết đã hết hạn'), findsOneWidget);
  });
  testWidgets('validates confirmation and signs out after updating',
      (tester) async {
    final fake = RecoveryFake();
    await open(tester, fake);
    await tester.enterText(
        find.byType(TextFormField).first, 'StrongPassword123');
    await tester.enterText(find.byType(TextFormField).last, 'Mismatch');
    await tester.tap(find.text('Lưu mật khẩu mới'));
    await tester.pumpAndSettle();
    expect(fake.saved, isNull);
    expect(find.text('Hai mật khẩu chưa khớp'), findsOneWidget);
    await tester.enterText(
        find.byType(TextFormField).last, 'StrongPassword123');
    await tester.tap(find.text('Lưu mật khẩu mới'));
    await tester.pumpAndSettle();
    expect(fake.saved, 'StrongPassword123');
    expect(fake.signedIn, isFalse);
    expect(find.text('Login destination'), findsOneWidget);
  });
  testWidgets('retrying sign out never resubmits an already changed password',
      (tester) async {
    final fake = RecoveryFake()..failSignOut = true;
    await open(tester, fake);
    for (final field in find.byType(TextFormField).evaluate().toList()) {
      await tester.enterText(find.byWidget(field.widget), 'StrongPassword123');
    }
    await tester.tap(find.text('Lưu mật khẩu mới'));
    await tester.pumpAndSettle();
    expect(fake.updates, 1);
    expect(find.textContaining('Đã đổi mật khẩu'), findsOneWidget);
    fake.failSignOut = false;
    await tester.tap(find.text('Tiếp tục đăng xuất'));
    await tester.pumpAndSettle();
    expect(fake.updates, 1);
    expect(find.text('Login destination'), findsOneWidget);
  });
}
