import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_account_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/data/tenant_account_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/widgets/tenant_accounts_dialog.dart';

class AccountsFake extends TenantAccountRepository {
  AccountsFake()
      : super(SupabaseClient('https://example.invalid', 'test-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool failLoad = false, failAction = false, granted = false, omitGrant = false;
  int changes = 0;
  @override
  Future<List<Map<String, dynamic>>> listAccounts(String id) async {
    if (failLoad) {
      throw const PostgrestException(
          message:
              'Could not find public.tenant_accounts_for_contract; deploy backend Supabase database/tenant_accounts.sql',
          code: 'PGRST202');
    }
    return granted
        ? [
            {'tenant_id': 't', 'revoked': false}
          ]
        : [];
  }

  @override
  Future<String> changeAccount(
      {required String contractId,
      required String tenantId,
      required String action,
      required String password}) async {
    changes++;
    if (failAction) {
      throw const FunctionException(status: 500, details: {
        'error':
            'Could not find RPC public.tenant_account_bind in schema cache; deploy Edge Function'
      });
    }
    granted = action != 'revoke' && !omitGrant;
    return 'Đã cấp quyền vào phòng.';
  }
}

void main() {
  final contract = ContractView(
      id: 'c',
      roomId: 'r',
      roomCode: 'P1',
      startDate: DateTime(2026),
      monthlyRent: 1000,
      depositAmount: 0,
      depositStatus: DepositStatus.held,
      status: ContractStatus.active,
      tenants: const [
        ContractTenantInfo(
            tenantId: 't',
            fullName: 'Nguyễn Văn A',
            phone: '0900000001',
            isRepresentative: true)
      ]);
  Future<void> open(WidgetTester tester, AccountsFake fake) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [tenantAccountRepositoryProvider.overrideWithValue(fake)],
        child: MaterialApp(
            home: Scaffold(body: TenantAccountsDialog(contract: contract)))));
    await tester.pumpAndSettle();
  }

  void noTechnicalText(WidgetTester tester) {
    final text = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data ?? '')
        .join(' ');
    final selectable = find
        .byType(SelectableText)
        .evaluate()
        .map((e) => (e.widget as SelectableText).data ?? '')
        .join(' ');
    expect(
        '$text $selectable',
        isNot(matches(RegExp(
            r'backend|Supabase|PGRST|schema|RPC|public\.|\.sql|deploy|Edge Function',
            caseSensitive: false))));
  }

  testWidgets(
      'unavailable account service shows safe retry feedback and locks provisioning',
      (tester) async {
    final fake = AccountsFake()..failLoad = true;
    await open(tester, fake);
    noTechnicalText(tester);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Cấp quyền'))
            .onPressed,
        isNull);
    fake.failLoad = false;
    await tester.tap(find.text('Thử tải lại'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Cấp quyền'))
            .onPressed,
        isNotNull);
    noTechnicalText(tester);
  });
  testWidgets(
      'grant acknowledgment does not display success when the grant is missing',
      (tester) async {
    final fake = AccountsFake()..omitGrant = true;
    await open(tester, fake);
    await tester.enterText(find.byType(TextField), 'StrongPass123');
    await tester.tap(find.text('Cấp quyền'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa xác minh được kết quả'), findsOneWidget);
    expect(find.textContaining('Đã cấp quyền vào phòng.'), findsNothing);
  });
  testWidgets(
      'failed provisioning is safe and retry succeeds without leaking server payload',
      (tester) async {
    final fake = AccountsFake()..failAction = true;
    await open(tester, fake);
    await tester.enterText(find.byType(TextField), 'StrongPass123');
    await tester.tap(find.text('Cấp quyền'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    noTechnicalText(tester);
    expect(find.textContaining('Chưa thể xử lý tài khoản'), findsOneWidget);
    expect(fake.granted, isFalse);
    fake.failAction = false;
    await tester.tap(find.text('Cấp quyền'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(fake.granted, isTrue);
    expect(fake.changes, 2);
    noTechnicalText(tester);
    expect(find.textContaining('Đã cấp quyền vào phòng.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
  });

  testWidgets('deleted tenant is flagged and cannot be granted an account',
      (tester) async {
    final deletedContract = ContractView(
        id: 'c',
        roomId: 'r',
        roomCode: 'P1',
        startDate: DateTime(2026),
        monthlyRent: 1000,
        depositAmount: 0,
        depositStatus: DepositStatus.held,
        status: ContractStatus.active,
        tenants: const [
          ContractTenantInfo(
              tenantId: 't',
              fullName: 'Binh',
              phone: '0900000004',
              isRepresentative: true,
              deleted: true)
        ]);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          tenantAccountRepositoryProvider.overrideWithValue(AccountsFake())
        ],
        child: MaterialApp(
            home: Scaffold(
                body: TenantAccountsDialog(contract: deletedContract)))));
    await tester.pumpAndSettle();
    expect(find.textContaining('đã bị xóa nên không thể cấp tài khoản'),
        findsOneWidget);
    final button = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Cấp quyền'));
    expect(button.onPressed, isNull);
  });
}
