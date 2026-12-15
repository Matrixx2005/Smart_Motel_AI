import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/data/contract_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/data/tenant_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/tenant.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/widgets/occupant_editor.dart';

SupabaseClient _client() => SupabaseClient('https://example.invalid', 'k',
    authOptions: const AuthClientOptions(autoRefreshToken: false));

class FakeTenants extends TenantRepository {
  FakeTenants() : super(_client());
  final created = <String>[];
  @override
  Future<Tenant> createTenant({
    required String propertyId,
    required String fullName,
    String? phone,
    String? idNumberLast4,
    String? hometown,
    String? note,
  }) async {
    created.add('$fullName|$phone');
    return Tenant(
        id: 'new-${created.length}',
        ownerId: 'o',
        fullName: fullName,
        phone: phone,
        createdAt: DateTime(2026));
  }
}

class FakeContracts extends ContractRepository {
  FakeContracts() : super(_client());
  final added = <String>[];
  @override
  Future<void> addTenantToContract({
    required String contractId,
    required String tenantId,
    required DateTime movedInAt,
    bool isRepresentative = false,
  }) async {
    added.add('$contractId:$tenantId:$isRepresentative');
  }
}

void main() {
  final contract = ContractView(
      id: 'c1',
      roomId: 'r',
      roomCode: 'VIP6',
      startDate: DateTime(2026, 11, 1),
      monthlyRent: 1000,
      depositAmount: 0,
      depositStatus: DepositStatus.held,
      status: ContractStatus.active,
      tenants: const [
        ContractTenantInfo(
            tenantId: 'a',
            fullName: 'Binh',
            phone: '0900000004',
            isRepresentative: true)
      ]);

  testWidgets('a second person is created and attached to the contract',
      (tester) async {
    final tenants = FakeTenants(), contracts = FakeContracts();
    await tester.pumpWidget(ProviderScope(
        overrides: [
          tenantRepositoryProvider.overrideWithValue(tenants),
          contractRepositoryProvider.overrideWithValue(contracts),
          tenantsProvider.overrideWith((ref) async => <Tenant>[]),
        ],
        child: MaterialApp(
            home: Scaffold(
                body:
                    AddOccupantDialog(contract: contract, propertyId: 'p')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm mới'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Họ và tên *'), 'Lan');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Số điện thoại'), '0912345678');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(tenants.created, ['Lan|0912345678']);
    expect(contracts.added, ['c1:new-1:false']);
  });

  testWidgets('invalid phone and empty name are rejected before saving',
      (tester) async {
    final tenants = FakeTenants(), contracts = FakeContracts();
    await tester.pumpWidget(ProviderScope(
        overrides: [
          tenantRepositoryProvider.overrideWithValue(tenants),
          contractRepositoryProvider.overrideWithValue(contracts),
          tenantsProvider.overrideWith((ref) async => <Tenant>[]),
        ],
        child: MaterialApp(
            home: Scaffold(
                body:
                    AddOccupantDialog(contract: contract, propertyId: 'p')))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm mới'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Số điện thoại'), '123');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Bắt buộc'), findsOneWidget);
    expect(find.text('Nhập SĐT di động Việt Nam hợp lệ'), findsOneWidget);
    expect(tenants.created, isEmpty);
    expect(contracts.added, isEmpty);
  });
}
