import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/auth/data/auth_repository.dart';
import 'package:quan_li_nha_tro/features/auth/presentation/tenant_login_page.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/application/tenant_portal_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/data/tenant_portal_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/tenant_portal_page.dart';

class LoginFake extends AuthRepository {
  LoginFake()
      : super(SupabaseClient('https://example.invalid', 'test-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  String? phone, email, password, requestedEmail;
  bool deny = false;
  @override
  Future<void> signInWithPhone(
      {required String phone, required String password}) async {
    this.phone = phone;
    this.password = password;
    if (deny) throw const AuthException('Invalid login credentials');
  }

  @override
  Future<void> signInWithPassword(
      {required String email, required String password}) async {
    this.email = email;
    this.password = password;
    if (deny) throw const AuthException('Invalid login credentials');
  }

  @override
  Future<void> linkTenantEmail(String email) async {
    requestedEmail = email;
  }
}

class EmptyPortal extends TenantPortalRepository {
  EmptyPortal()
      : super(SupabaseClient('https://example.invalid', 'test-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));

  @override
  Future<List<Map<String, dynamic>>> myContracts() async => [];
}

void main() {
  Future<void> open(WidgetTester tester, LoginFake fake) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const TenantLoginPage(),
        )));
  }

  testWidgets(
      'tenant logs in with canonical phone and unchanged owner password, without OTP',
      (tester) async {
    final fake = LoginFake();
    await open(tester, fake);
    await tester.enterText(find.byType(TextFormField).first, '+84 900 000 001');
    await tester.enterText(find.byType(TextFormField).last, 'OwnerPassword123');
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
    expect(fake.phone, '84900000001');
    expect(fake.password, 'OwnerPassword123');
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text('Quên mật khẩu?'), findsOneWidget);
  });
  testWidgets(
      'tenant can sign in with a verified email using the same password',
      (tester) async {
    final fake = LoginFake();
    await open(tester, fake);
    await tester.enterText(find.byType(TextFormField).first, 'Tenant@');
    await tester.enterText(find.byType(TextFormField).last, 'OwnerPassword123');
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập địa chỉ email hợp lệ'), findsOneWidget);
    expect(fake.email, isNull);
    await tester.enterText(
        find.byType(TextFormField).first, ' Tenant@Example.com ');
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
    expect(fake.email, 'tenant@example.com');
    expect(fake.phone, isNull);
    expect(fake.password, 'OwnerPassword123');
  });
  testWidgets('a signed-in tenant can request confirmation for their email',
      (tester) async {
    final fake = LoginFake();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(fake),
        tenantPortalRepositoryProvider.overrideWithValue(EmptyPortal()),
        currentUserProvider.overrideWithValue(const User(
            id: 'tenant',
            aud: 'authenticated',
            appMetadata: {'tenant_account': true},
            userMetadata: {},
            createdAt: '2026-01-01')),
      ],
      child: const MaterialApp(home: TenantPortalPage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thêm email đăng nhập'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), ' Tenant@Example.com ');
    await tester.tap(find.widgetWithText(FilledButton, 'Gửi xác nhận'));
    await tester.pumpAndSettle();
    expect(fake.requestedEmail, 'tenant@example.com');
    expect(find.textContaining('Hãy mở email'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'invalid phone never reaches authentication; login failures remain recoverable',
      (tester) async {
    final fake = LoginFake()..deny = true;
    await open(tester, fake);
    await tester.enterText(find.byType(TextFormField).first, '1234');
    await tester.enterText(find.byType(TextFormField).last, 'WrongPassword123');
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
    expect(fake.phone, isNull);
    expect(find.text('Nhập SĐT di động Việt Nam hợp lệ'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '0900000001');
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể đăng nhập.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Đăng nhập'), findsOneWidget);
  });
}
