import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/rooms/application/room_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_expiry_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/renewal_request_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/data/contract_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/data/tenant_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/tenants_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

ContractView contract(ContractStatus status,
        {List<ContractTenantInfo>? tenants}) =>
    ContractView(
      id: 'c',
      roomId: 'r',
      roomCode: 'P1',
      startDate: DateTime(2026, 1, 1),
      monthlyRent: 1000000,
      depositAmount: 0,
      depositStatus: DepositStatus.held,
      status: status,
      endedAt: status == ContractStatus.ended ? DateTime(2026, 6, 1) : null,
      tenants: tenants ??
          const [
            ContractTenantInfo(
                tenantId: 't1', fullName: 'Bình', isRepresentative: true),
            ContractTenantInfo(
                tenantId: 't2', fullName: 'Lan', isRepresentative: false),
          ],
    );

class FakeContracts extends ContractRepository {
  FakeContracts(super.client, this.rows);
  List<ContractView> rows;
  String? ended;
  @override
  Future<bool> endContract(
      {required String contractId, required DateTime endedAt}) async {
    ended = contractId;
    rows = [contract(ContractStatus.ended)];
    return true;
  }
}

class FakeTenants extends TenantRepository {
  FakeTenants(super.client);
  final deleted = <String>[];
  @override
  Future<void> softDeleteTenant(String tenantId) async {
    // t2 still lives in another active contract.
    if (tenantId == 't2') {
      throw StateError('Người này đang ở hợp đồng khác.');
    }
    deleted.add(tenantId);
  }
}

void main() {
  late SupabaseClient client;
  setUp(() => client = SupabaseClient('https://example.invalid', 'k',
      authOptions: const AuthClientOptions(autoRefreshToken: false)));
  tearDown(() => client.dispose());

  Future<(FakeContracts, FakeTenants)> mount(
      WidgetTester tester, ContractView start) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final contracts = FakeContracts(client, [start]);
    final tenants = FakeTenants(client);
    final property = Property(
      id: 'p',
      name: 'Nhà',
      ownerId: 'u',
      defaultBillingDay: 1,
      defaultDueDay: 10,
      currency: 'VND',
      createdAt: DateTime(2020),
      tenantPortalShowBilling: true,
      tenantPortalAllowRequests: true,
      waterBillingMethod: WaterBillingMethod.perM3,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        canManageProvider.overrideWithValue(true),
        currentUserProvider.overrideWithValue(null),
        currentPropertyProvider.overrideWithValue(property),
        myPropertiesProvider.overrideWith((ref) async => [property]),
        roomsProvider.overrideWith((ref) async => []),
        tenantsProvider.overrideWith((ref) async => []),
        renewalRequestsProvider.overrideWith((ref) async => {}),
        contractTodayProvider.overrideWithValue(DateTime(2026, 6, 1)),
        contractRepositoryProvider.overrideWithValue(contracts),
        tenantRepositoryProvider.overrideWithValue(tenants),
        contractsProvider.overrideWith((ref) async => contracts.rows),
      ],
      child: const MaterialApp(home: TenantsPage(initialTab: 1)),
    ));
    await tester.pumpAndSettle();
    return (contracts, tenants);
  }

  testWidgets('ending a contract can remove its tenants from the list',
      (tester) async {
    final (contracts, tenants) =
        await mount(tester, contract(ContractStatus.active));
    await tester.tap(find.text('Kết thúc hợp đồng'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa người thuê khỏi danh sách'), findsOneWidget);
    // Keep Lan, remove only Bình.
    await tester.tap(find.byKey(const ValueKey('remove-tenant-t2')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Kết thúc hợp đồng'));
    await tester.pumpAndSettle();
    expect(contracts.ended, 'c');
    expect(tenants.deleted, ['t1']);
    expect(find.textContaining('đã xóa 1 người thuê'), findsOneWidget);
  });

  testWidgets('ended contracts offer removal; busy tenants are kept',
      (tester) async {
    final (_, tenants) = await mount(tester, contract(ContractStatus.ended));
    await tester.tap(find.byKey(const ValueKey('remove-tenants-c')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa 2 người'));
    await tester.pumpAndSettle();
    expect(tenants.deleted, ['t1']);
    expect(find.textContaining('giữ lại 1 người'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no removal button when everyone is already removed',
      (tester) async {
    await mount(
        tester,
        contract(ContractStatus.ended, tenants: const [
          ContractTenantInfo(
              tenantId: 't1',
              fullName: 'Bình',
              isRepresentative: true,
              deleted: true),
        ]));
    expect(find.byKey(const ValueKey('remove-tenants-c')), findsNothing);
  });
}
