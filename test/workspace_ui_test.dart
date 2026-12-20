import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:quan_li_nha_tro/core/theme/theme_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:quan_li_nha_tro/shared/widgets/app_shell.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/auth/presentation/login_page.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/application/payment_reminder_providers.dart';
import 'package:quan_li_nha_tro/features/billing/domain/invoice.dart';
import 'package:quan_li_nha_tro/features/rooms/application/room_snapshot_providers.dart';
import 'package:quan_li_nha_tro/features/rooms/presentation/room_detail_page.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';
import 'package:quan_li_nha_tro/features/dashboard/presentation/dashboard_page.dart';
import 'package:quan_li_nha_tro/features/expenses/application/expense_providers.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/reports/presentation/reports_page.dart';
import 'package:quan_li_nha_tro/features/rooms/application/room_providers.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/rooms/presentation/rooms_page.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/application/tenant_requests_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/billing_page.dart';
import 'package:quan_li_nha_tro/features/cash_ledger/application/cash_ledger_providers.dart';
import 'package:quan_li_nha_tro/features/cash_ledger/presentation/cash_ledger_page.dart';
import 'package:quan_li_nha_tro/features/expenses/presentation/expenses_page.dart';
import 'package:quan_li_nha_tro/features/maintenance/application/maintenance_providers.dart';
import 'package:quan_li_nha_tro/features/maintenance/presentation/maintenance_page.dart';
import 'package:quan_li_nha_tro/features/members/domain/property_member.dart';
import 'package:quan_li_nha_tro/features/members/presentation/members_page.dart';
import 'package:quan_li_nha_tro/features/properties/presentation/properties_page.dart';
import 'package:quan_li_nha_tro/features/services/application/service_providers.dart';
import 'package:quan_li_nha_tro/features/services/presentation/services_page.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/presentation/tenant_requests_page.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/application/renewal_request_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/presentation/tenants_page.dart';

final _capture = GlobalKey();
final _property = Property.fromJson({
  'id': 'p',
  'name': 'Nhà trọ An Nhiên',
  'address': '28 Nguyễn Văn Cừ, Quận 5, TP. Hồ Chí Minh',
  'owner_id': 'u',
  'default_billing_day': 1,
  'default_due_day': 10,
  'currency': 'VND',
  'created_at': '2026-01-01',
  'water_billing_method': 'per_m3'
});
final _rooms = List.generate(
    12,
    (i) => Room(
        id: 'r$i',
        propertyId: 'p',
        code: 'P${101 + i}',
        baseRent: 2500000 + i * 50000,
        status: i < 9
            ? RoomStatus.occupied
            : i < 11
                ? RoomStatus.available
                : RoomStatus.maintenance,
        createdAt: DateTime(2026),
        areaM2: 22 + i.toDouble(),
        floor: 1 + i ~/ 4,
        amenities: const ['Wifi', 'Điều hòa', 'Cửa sổ']));

void main() {
  setUpAll(() async {
    final geist = FontLoader(AppTheme.fontFamily)
      ..addFont(rootBundle.load('assets/fonts/Geist.ttf'));
    await geist.load();
    final symbols = FontLoader('MaterialSymbolsOutlined')
      ..addFont(rootBundle.load('assets/fonts/MaterialSymbolsOutlined.ttf'));
    await symbols.load();
    final sdk = Platform.environment['FLUTTER_ROOT'];
    if (sdk != null) {
      final path = '$sdk/bin/cache/artifacts/material_fonts';
      final roboto = File('$path/roboto-regular.ttf');
      if (await roboto.exists()) {
        for (final family in ['Roboto', 'Ahem']) {
          final font = FontLoader(family)
            ..addFont(roboto.readAsBytes().then((v) => ByteData.sublistView(v)))
            ..addFont(File('$path/roboto-bold.ttf')
                .readAsBytes()
                .then((v) => ByteData.sublistView(v)));
          await font.load();
        }
        final icons = FontLoader('MaterialIcons')
          ..addFont(File('$path/materialicons-regular.otf')
              .readAsBytes()
              .then((v) => ByteData.sublistView(v)));
        await icons.load();
      }
    }
  });
  Future<GoRouter> open(WidgetTester tester, String path, Size size,
      {bool brokenRevenue = false,
      bool reducedMotion = true,
      ThemeMode initialMode = ThemeMode.dark}) async {
    SharedPreferences.setMockInitialValues(
        {ThemeModeController.preferenceKey: initialMode.name});
    final preferences = await SharedPreferences.getInstance();
    var attempts = 0;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(initialLocation: path, routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      ShellRoute(
          builder: (context, state, child) =>
              AppShell(currentPath: state.uri.path, child: child),
          routes: [
            GoRoute(
                path: '/dashboard', builder: (_, __) => const DashboardPage()),
            GoRoute(
                path: '/rooms',
                builder: (_, state) =>
                    RoomsPage(initialRoomId: state.uri.queryParameters['room']),
                routes: [
                  GoRoute(
                      path: ':id',
                      builder: (_, state) =>
                          RoomDetailPage(roomId: state.pathParameters['id']!)),
                ]),
            GoRoute(path: '/reports', builder: (_, __) => const ReportsPage()),
            GoRoute(path: '/billing', builder: (_, __) => const BillingPage()),
            GoRoute(path: '/tenants', builder: (_, __) => const TenantsPage()),
            GoRoute(
                path: '/services', builder: (_, __) => const ServicesPage()),
            GoRoute(
                path: '/maintenance',
                builder: (_, __) => const MaintenancePage()),
            GoRoute(
                path: '/tenant-requests',
                builder: (_, __) => const TenantRequestsPage()),
            GoRoute(
                path: '/expenses', builder: (_, __) => const ExpensesPage()),
            GoRoute(
                path: '/cash-ledger',
                builder: (_, __) => const CashLedgerPage()),
            GoRoute(
                path: '/properties',
                builder: (_, __) => const PropertiesPage()),
            GoRoute(path: '/members', builder: (_, __) => const MembersPage()),
          ]),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          themePreferencesProvider.overrideWithValue(preferences),
          currentUserProvider.overrideWithValue(null),
          myPropertiesProvider.overrideWith((ref) async => [_property]),
          roomsProvider.overrideWith((ref) async => _rooms),
          canManageProvider.overrideWithValue(true),
          currentMemberRoleProvider
              .overrideWith((ref) async => MemberRole.owner),
          memberRoleForPropertyProvider
              .overrideWith((ref, id) async => MemberRole.owner),
          propertyMembersProvider.overrideWith((ref) async => []),
          propertyServicesProvider.overrideWith((ref) async => []),
          maintenanceTasksProvider.overrideWith((ref) async => []),
          tenantsProvider.overrideWith((ref) async => []),
          renewalRequestsProvider.overrideWith((ref) async => {}),
          meterReadingsProvider.overrideWith((ref, period) async => []),
          meterSheetProvider.overrideWith((ref, period) async => []),
          meterUsageProvider.overrideWith((ref, range) async => []),
          currentElectricityRateProvider.overrideWith((ref, period) async => null),
          currentWaterRateProvider.overrideWith((ref, period) async => null),
          invoicesForPeriodProvider.overrideWith((ref, period) async => []),
          expensesForMonthProvider.overrideWith((ref, period) async => []),
          cashLedgerProvider.overrideWith((ref, period) async => []),
          tenantRequestsProvider('p')
              .overrideWith((ref) async => const TenantRequestPage([], 0)),
          dashboardStatsProvider.overrideWith((ref) async =>
              const DashboardStats(
                  revenueThisMonth: 27500000, outstandingDebt: 4200000)),
          monthlyExpenseTotalProvider.overrideWith((ref) async => 3200000),
          expenseSeriesProvider.overrideWith((ref) async => []),
          revenueSeriesProvider.overrideWith((ref) async {
            if (brokenRevenue && attempts++ == 0) {
              throw const PostgrestException(
                  message:
                      'Could not find public.billing_financial_summary in schema cache',
                  code: 'PGRST202');
            }
            return List.generate(
                6,
                (i) => MonthlyRevenue(
                    month: DateTime(2026, 6 + i),
                    amount: [
                      14000000,
                      18500000,
                      16300000,
                      23000000,
                      24800000,
                      27500000
                    ][i]));
          }),
          contractsProvider.overrideWith((ref) async => []),
          outstandingInvoicesProvider.overrideWith((ref) async => [
                InvoiceView(
                    id: 'inv-r9',
                    contractId: 'c9',
                    roomId: 'r9',
                    roomCode: 'P110',
                    periodMonth: DateTime(2026, 11),
                    dueDate: DateTime(2026, 11, 10),
                    subtotal: 2950000,
                    previousBalance: 0,
                    total: 2950000,
                    paidAmount: 0,
                    status: InvoiceStatus.overdue,
                    items: const []),
              ]),
          paymentReminderStatusProvider.overrideWith((ref) async => {}),
          roomRequestsProvider.overrideWith((ref, key) async => []),
          tenantRequestCountsProvider('p').overrideWith((ref) async =>
              const TenantRequestCounts(newCount: 3, inProgress: 2)),
          for (final room in _rooms)
            roomCoverPhotoProvider(room.id).overrideWith((ref) async => null),
        ],
        child: Consumer(
            builder: (context, ref, child) => RepaintBoundary(
                key: _capture,
                child: MaterialApp.router(
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.arcticLight,
                    darkTheme: AppTheme.arctic,
                    themeMode: ref.watch(themeModeProvider),
                    builder: (context, child) => MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(disableAnimations: reducedMotion),
                          child: child!,
                        ),
                    routerConfig: router)))));
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    if (Platform.environment['UPDATE_UI_PREVIEWS'] != '1') return;
    final boundary =
        _capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/ui_review/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('desktop dashboard and navigation search are usable',
      (tester) async {
    await open(tester, '/dashboard', const Size(1440, 1080));
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'dashboard_desktop');
    await tester.tap(find.text('Đi đến chức năng…    Ctrl K'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hoa don');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Điện nước & Hóa đơn'));
    await tester.pumpAndSettle();
    expect(find.byType(BillingPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('mobile dashboard and short-screen drawer do not overflow',
      (tester) async {
    await open(tester, '/dashboard', const Size(390, 844));
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'dashboard_mobile');
    await tester.tap(find.byTooltip('Mở danh mục'));
    await tester.pumpAndSettle();
    expect(find.text('QUẢN TRỊ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('rooms switch between cards and table and stay usable on mobile',
      (tester) async {
    await open(tester, '/rooms', const Size(1440, 1000));
    expect(find.text('/ tháng'), findsWidgets);
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'rooms_desktop');
    await tester.tap(find.byTooltip('Xem dạng bảng'));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsOneWidget);
    await tester.tap(find.byTooltip('Xem dạng thẻ'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(390, 844);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'rooms_mobile');
    await tester.tap(find.byTooltip('Xem sơ đồ 3D'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'rooms_spatial_mobile');
  });

  testWidgets(
      'sidebar expands and collapses with motion without losing navigation',
      (tester) async {
    await open(tester, '/dashboard', const Size(1440, 1080),
        reducedMotion: false);
    await tester.tap(find.byTooltip('Thu gọn menu'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Mở rộng menu'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tổng quan'), findsWidgets);
  });

  testWidgets('all workspace destinations fit desktop and mobile',
      (tester) async {
    final router = await open(tester, '/services', const Size(1440, 1000));
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      final container = ProviderScope.containerOf(
          tester.element(find.byType(AppShell)),
          listen: false);
      await container.read(themeModeProvider.notifier).setMode(mode);
      await tester.pumpAndSettle();
      for (final size in [const Size(1440, 1000), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        await tester.binding.setSurfaceSize(size);
        for (final destination in AppShell.menu) {
          router.go(destination.path);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: '${destination.path} at $size');
          await screenshot(tester,
              '${destination.path.substring(1)}_${size.width.toInt()}_${mode.name}');
        }
      }
    }
  });

  testWidgets('account menu navigates and shows account details',
      (tester) async {
    await open(tester, '/dashboard', const Size(1440, 1000));
    await tester.tap(find.byTooltip('Tài khoản và truy cập nhanh'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PopupMenuItem<String>, 'Phòng trọ 3D'),
        findsOneWidget);
    await screenshot(tester, 'account_menu_dark');
    await tester
        .tap(find.widgetWithText(PopupMenuItem<String>, 'Phòng trọ 3D'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomsPage), findsOneWidget);
    await tester.tap(find.byTooltip('Tài khoản và truy cập nhanh'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(PopupMenuItem<String>, 'Thông tin tài khoản'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Vai trò · ${MemberRole.owner.label}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'light toggle persists and narrow account menu keeps icons visible',
      (tester) async {
    await open(tester, '/dashboard', const Size(320, 640));
    final account = find.byTooltip('Tài khoản và truy cập nhanh');
    final theme = find.byTooltip('Chuyển sang giao diện sáng');
    for (final icon in [account, theme, find.byTooltip('Tìm chức năng')]) {
      final rect = tester.getRect(icon);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
    }
    await tester.tap(theme);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(AppShell))).brightness,
        Brightness.light);
    expect(
        (await SharedPreferences.getInstance())
            .getString(ThemeModeController.preferenceKey),
        'light');
    expect(find.byIcon(AppIcons.darkMode), findsOneWidget);
    await tester.tap(account);
    await tester.pumpAndSettle();
    final item = find.widgetWithText(PopupMenuItem<String>, 'Phòng trọ 3D');
    final bounds = tester.getRect(item);
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(320));
    await screenshot(tester, 'account_menu_light_mobile');
    final logout = find.widgetWithText(PopupMenuItem<String>, 'Đăng xuất');
    await tester.ensureVisible(logout);
    await tester.pumpAndSettle();
    final icon = find.descendant(of: logout, matching: find.byType(Icon));
    expect(tester.getRect(logout).contains(tester.getCenter(icon)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 420);
    await tester.binding.setSurfaceSize(const Size(320, 420));
    await tester.pumpAndSettle();
    await tester.tap(account);
    await tester.pumpAndSettle();
    await tester.ensureVisible(logout);
    await tester.pumpAndSettle();
    final iconBounds = tester.getRect(icon);
    expect(iconBounds.top, greaterThanOrEqualTo(0));
    expect(iconBounds.bottom, lessThanOrEqualTo(420));
    expect(tester.getRect(logout).contains(iconBounds.topLeft), isTrue);
    expect(tester.getRect(logout).contains(iconBounds.bottomRight), isTrue);
    await screenshot(tester, 'account_menu_light_short_screen');
    expect(tester.takeException(), isNull);
  });

  testWidgets('3D room selection shows payment status and opens room details',
      (tester) async {
    await open(tester, '/dashboard', const Size(1440, 1080));
    final selector = find.byKey(const ValueKey('room-r0'));
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('P110').last);
    await tester.pumpAndSettle();
    expect(find.text('Quá hạn thanh toán'), findsOneWidget);
    expect(find.byKey(const ValueKey('send-payment-reminder')), findsOneWidget);
    await screenshot(tester, 'dashboard_room_payment_panel');
    final openRoom = find.text('Mở phòng');
    await tester.ensureVisible(openRoom);
    await tester.tap(openRoom);
    await tester.pumpAndSettle();
    expect(find.text('Phòng P110'), findsWidgets);
    expect(find.text('Khoản chưa thanh toán'), findsOneWidget);
    expect(find.text('Yêu cầu hỗ trợ'), findsOneWidget);
    expect(find.text('Gửi nhắc nộp tiền'), findsOneWidget);
    await screenshot(tester, 'room_detail_page');
    await tester.tap(find.byTooltip('Quay lại sơ đồ phòng'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-r9')), findsOneWidget);
    expect(find.text('Quản lý phòng'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'clearing a room search clears both the input and filtered 3D view',
      (tester) async {
    await open(tester, '/rooms', const Size(1440, 1080));
    final search =
        find.widgetWithText(TextField, 'Tìm theo mã phòng, tầng, ghi chú...');
    await tester.enterText(search, 'khong-co-phong');
    await tester.pumpAndSettle();
    expect(find.text('Không có phòng nào khớp bộ lọc'), findsOneWidget);
    await tester.tap(find.text('Xóa lọc'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.text('Không gian phòng 3D'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('tabs and filter chips inherit the bundled workspace font',
      (tester) async {
    final router = await open(tester, '/billing', const Size(390, 844));
    final tab = tester.element(find.text('Điện'));
    expect(DefaultTextStyle.of(tab).style.fontFamily, AppTheme.fontFamily);
    router.go('/tenant-requests');
    await tester.pumpAndSettle();
    final chip = tester.element(find.text('Tất cả'));
    expect(DefaultTextStyle.of(chip).style.fontFamily, AppTheme.fontFamily);
  });

  testWidgets(
      'reports cards support unbounded height and desktop sign-in is responsive',
      (tester) async {
    final router = await open(tester, '/reports', const Size(1440, 1000));
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'reports_desktop');
    router.go('/login');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'login_desktop');
    tester.view.physicalSize = const Size(360, 780);
    await tester.binding.setSurfaceSize(const Size(360, 780));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'login_mobile');
  });
  testWidgets(
      'mobile revenue errors are friendly, retry recovers and chart fits',
      (tester) async {
    await open(tester, '/reports', const Size(390, 844), brokenRevenue: true);
    expect(find.textContaining('PostgrestException'), findsNothing);
    expect(find.textContaining('billing_financial_summary'), findsNothing);
    expect(find.text('Chưa tải được doanh thu.'), findsWidgets);
    final retry = find.text('Thử lại').first;
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Chưa tải được doanh thu.'), findsNothing);
    await tester.ensureVisible(find.text('Tiền thực thu theo ngày thanh toán'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'reports_mobile_fixed');
  });
}
