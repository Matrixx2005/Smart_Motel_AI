import 'package:flutter/material.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';
import 'package:quan_li_nha_tro/features/dashboard/presentation/dashboard_page.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/rooms/application/room_providers.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_expiry_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/data/contract_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract_expiry.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/tenant.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/tenants_page.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/widgets/contract_date_field.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/widgets/contract_expiry_notice.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/widgets/renew_contract_dialog.dart';
import 'package:quan_li_nha_tro/routing/app_router.dart';

ContractView fixture(
  DateTime? end, {
  ContractStatus status = ContractStatus.active,
}) =>
    ContractView(
      id: 'c',
      roomId: 'r',
      roomCode: 'P1',
      startDate: DateTime(2020),
      endDate: end,
      monthlyRent: 1000000,
      depositAmount: 500000,
      depositStatus: DepositStatus.held,
      status: status,
      tenants: [],
    );

class FakeContracts extends ContractRepository {
  FakeContracts(this.client, this.rows) : super(client);
  final SupabaseClient client;
  List<ContractView> rows;
  bool fail = false;
  int renewals = 0;
  int? newRent;
  final savedRequests = <String>[];
  String? savedProperty;
  String? savedTenantName;
  bool failNextSave = false;

  @override
  Future<String> saveContract({
    required String requestId,
    required String propertyId,
    required String roomId,
    required DateTime startDate,
    required int monthlyRent,
    required int depositAmount,
    String? tenantId,
    String? newTenantName,
    String? newTenantPhone,
    DateTime? endDate,
    int? billingDay,
  }) async {
    savedRequests.add(requestId);
    savedProperty = propertyId;
    savedTenantName = newTenantName;
    if (failNextSave) {
      failNextSave = false;
      throw StateError('Mất kết nối. Vui lòng thử lại.');
    }
    rows = [fixture(endDate)];
    return requestId;
  }

  @override
  Future<void> renewContract({
    required String contractId,
    required DateTime endDate,
    int? monthlyRent,
  }) async {
    if (fail) {
      throw const ContractValidationException('Không thể lưu gia hạn lúc này.');
    }
    renewals++;
    newRent = monthlyRent;
    rows = [fixture(endDate)];
  }
}

void main() {
  final today = contractCalendarDay(DateTime.now());
  late SupabaseClient client;
  late FakeContracts repository;
  late ProviderContainer container;
  bool loadFails = false;
  final property = Property(
    id: 'p',
    name: 'Nhà trọ thử',
    ownerId: 'u',
    defaultBillingDay: 1,
    defaultDueDay: 10,
    currency: 'VND',
    createdAt: DateTime(2020),
    tenantPortalShowBilling: true,
    tenantPortalAllowRequests: true,
    waterBillingMethod: WaterBillingMethod.perM3,
  );

  setUp(() {
    client = SupabaseClient('https://example.invalid', 'test-public-key');
    loadFails = false;
    repository = FakeContracts(client, [
      fixture(today.add(const Duration(days: 2))),
    ]);
    container = ProviderContainer(
      overrides: [
        canManageProvider.overrideWithValue(true),
        currentUserProvider.overrideWithValue(null),
        currentPropertyProvider.overrideWithValue(property),
        myPropertiesProvider.overrideWith((ref) async => [property]),
        roomsProvider.overrideWith(
          (ref) async => [
            Room(
              id: 'r',
              propertyId: 'p',
              code: 'P1',
              baseRent: 1000000,
              status: RoomStatus.available,
              createdAt: DateTime(2020),
            ),
          ],
        ),
        tenantsProvider.overrideWith(
          (ref) async => [
            Tenant(
              id: 't',
              ownerId: 'u',
              fullName: 'An',
              createdAt: DateTime(2020),
            ),
          ],
        ),
        dashboardStatsProvider.overrideWith(
          (ref) async =>
              const DashboardStats(revenueThisMonth: 0, outstandingDebt: 0),
        ),
        contractTodayProvider.overrideWithValue(today),
        contractRepositoryProvider.overrideWithValue(repository),
        contractsProvider.overrideWith((ref) async {
          if (loadFails) throw Exception('offline');
          return repository.rows;
        }),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await client.dispose();
  });

  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'banner includes overdue, today and day 30; excludes ended and undated',
    (tester) async {
      repository.rows = [
        fixture(today.subtract(const Duration(days: 1))),
        fixture(today),
        fixture(today.add(const Duration(days: 30))),
        fixture(null),
        fixture(today, status: ContractStatus.ended),
        fixture(today.add(const Duration(days: 31))),
      ];
      await mount(tester, const Scaffold(body: ContractExpiryNotice()));
      expect(
        find.text(
          '2 hợp đồng đến hạn trong 30 ngày tới • 1 hợp đồng đã quá hạn.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets('dashboard lists each expiring contract with a renew button',
      (tester) async {
    final end = today.add(const Duration(days: 2));
    await mount(
        tester,
        const Scaffold(
            body: SingleChildScrollView(
                child: ContractExpiryNotice(listContracts: true))));
    expect(find.text('Phòng P1'), findsOneWidget);
    expect(
        find.text('(chưa có người thuê) · hết hạn '
            '${end.day}/${end.month}/${end.year} · Còn 2 ngày'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('renew-c')));
    await tester.pumpAndSettle();
    expect(find.byType(RenewContractDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('no warning for undated or ended contracts', (tester) async {
    repository.rows = [
      fixture(null),
      fixture(today, status: ContractStatus.ended),
    ];
    await mount(tester, const Scaffold(body: ContractExpiryNotice()));
    expect(find.text('Hợp đồng sắp hết hạn'), findsNothing);
  });
  testWidgets('banner failure is visible and can retry', (tester) async {
    loadFails = true;
    await mount(tester, const Scaffold(body: ContractExpiryNotice()));
    expect(find.text('Không tải được nhắc hạn hợp đồng.'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    loadFails = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Không tải được nhắc hạn hợp đồng.'), findsNothing);
    expect(find.text('Hợp đồng sắp hết hạn'), findsOneWidget);
  });
  testWidgets(
    'contract tab shows deadline and renewal button on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, const TenantsPage(initialTab: 1));
      expect(find.text('Còn 2 ngày'), findsOneWidget);
      expect(find.text('Gia hạn'), findsOneWidget);
      await tester.ensureVisible(find.text('Gia hạn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gia hạn'));
      await tester.pumpAndSettle();
      expect(find.byType(RenewContractDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'renewal validation, optional rent and refresh clear the warning',
    (tester) async {
      await mount(tester, const TenantsPage(initialTab: 1));
      await tester.ensureVisible(find.text('Gia hạn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gia hạn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu gia hạn'));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng chọn ngày hết hạn mới.'), findsOneWidget);
      expect(repository.renewals, 0);
      final end = today.add(const Duration(days: 90));
      tester
          .widget<ContractDateField>(find.byType(ContractDateField))
          .onChanged(end);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu gia hạn'));
      await tester.pumpAndSettle();
      expect(repository.renewals, 1);
      expect(repository.newRent, isNull);
      expect(find.byType(RenewContractDialog), findsNothing);
      expect(find.text('Hợp đồng sắp hết hạn'), findsNothing);
      expect(find.text('Còn 90 ngày'), findsOneWidget);
    },
  );
  testWidgets(
    'renewal accepts new rent, rejects negative rent and keeps errors visible',
    (tester) async {
      await mount(
        tester,
        Scaffold(body: RenewContractDialog(contract: repository.rows.first)),
      );
      tester
          .widget<ContractDateField>(find.byType(ContractDateField))
          .onChanged(today.add(const Duration(days: 90)));
      await tester.pumpAndSettle();
      // A minus sign cannot be typed into a money field at all.
      await tester.enterText(find.byType(TextFormField), '-1');
      await tester.pump();
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField))
              .controller!
              .text,
          '1');
      // Amounts are grouped while typing, Vietnamese style.
      await tester.enterText(find.byType(TextFormField), '2000000');
      await tester.pump();
      expect(find.text('2.000.000'), findsOneWidget);
      expect(repository.renewals, 0);
      repository.fail = true;
      await tester.enterText(find.byType(TextFormField), '2000000');
      await tester.tap(find.text('Lưu gia hạn'));
      await tester.pumpAndSettle();
      expect(find.text('Không thể lưu gia hạn lúc này.'), findsOneWidget);
      expect(find.byType(RenewContractDialog), findsOneWidget);
    },
  );
  testWidgets('renewal submits a new rent and preserves the active contract', (
    tester,
  ) async {
    await mount(tester, const TenantsPage(initialTab: 1));
    await tester.ensureVisible(find.text('Gia hạn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gia hạn'));
    await tester.pumpAndSettle();
    tester
        .widget<ContractDateField>(find.byType(ContractDateField))
        .onChanged(today.add(const Duration(days: 90)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '2000000');
    await tester.tap(find.text('Lưu gia hạn'));
    await tester.pumpAndSettle();
    expect(repository.newRent, 2000000);
    expect(repository.rows.single.status, ContractStatus.active);
    expect(find.byType(RenewContractDialog), findsNothing);
  });

  testWidgets('ended contracts have no renewal action', (tester) async {
    repository.rows = [fixture(today, status: ContractStatus.ended)];
    await mount(tester, const TenantsPage(initialTab: 1));
    expect(find.text('Gia hạn'), findsNothing);
    expect(find.text('Kết thúc hợp đồng'), findsNothing);
    expect(find.textContaining('Quá hạn'), findsNothing);
  });
  testWidgets('creation date picker is optional and has a clear action', (
    tester,
  ) async {
    await mount(tester, const TenantsPage(initialTab: 1));
    await tester.tap(find.text('Tạo hợp đồng'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(ContractDateField));
    final field = tester.widget<ContractDateField>(
      find.byType(ContractDateField),
    );
    expect(field.allowClear, isTrue);
    expect(field.value, isNull);
    field.onChanged(today.add(const Duration(days: 100)));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ ngày hết hạn'), findsOneWidget);
    await tester.tap(find.text('Bỏ ngày hết hạn'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ContractDateField>(find.byType(ContractDateField)).value,
      isNull,
    );
  });
  testWidgets('dashboard button opens the real contract tab route', (
    tester,
  ) async {
    final router = container.read(appRouterProvider);
    router.go('/dashboard');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DashboardPage), findsOneWidget);
    await tester.ensureVisible(find.text('Mở Người thuê & hợp đồng'));
    await tester.tap(find.text('Mở Người thuê & hợp đồng'));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.toString(),
      '/tenants?tab=contracts',
    );
    expect(find.text('Còn 2 ngày'), findsOneWidget);
    expect(find.text('Gia hạn'), findsOneWidget);
  });
  testWidgets(
      'contract form submits a new tenant once and retains its request ID on retry',
      (tester) async {
    repository.failNextSave = true;
    await mount(tester, const TenantsPage(initialTab: 1));
    await tester.tap(find.text('Tạo hợp đồng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm mới'));
    await tester.pumpAndSettle();
    final name = find.widgetWithText(TextFormField, 'Họ và tên *');
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Người thuê mới');
    final room = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(room);
    await tester.tap(room);
    await tester.pumpAndSettle();
    await tester.tap(find.text('P1').last);
    await tester.pumpAndSettle();
    final save = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(FilledButton));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Mất kết nối. Vui lòng thử lại.'), findsOneWidget);
    expect(find.text('Người thuê mới'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.savedRequests, hasLength(2));
    expect(repository.savedRequests.toSet(), hasLength(1));
    expect(repository.savedProperty, property.id);
    expect(repository.savedTenantName, 'Người thuê mới');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
