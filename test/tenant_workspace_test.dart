import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/billing/application/payment_reminder_providers.dart';
import 'package:quan_li_nha_tro/features/billing/data/payment_reminder_repository.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_info.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_reminder.dart';
import 'package:quan_li_nha_tro/features/chat/data/chat_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/application/tenant_portal_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/data/tenant_portal_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_extras.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/tenant_portal_page.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/application/request_evidence_providers.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/tenant_request_portal_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';
import 'tenant_chat_widgets_test.dart' show FakeChat;

class PortalFake extends TenantPortalRepository {
  PortalFake()
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  bool failDetails = false, showBilling = true;
  @override
  Future<List<Map<String, dynamic>>> myContracts() async => [
        {
          'contract_id': 'contract',
          'property_name': 'Nhà trọ An Nhiên',
          'room_code': 'VIP6',
          'phone': '0900000001',
        }
      ];
  @override
  Future<TenantPortalResult?> lookupContract(String id) async {
    if (failDetails) throw const FormatException('Unavailable');
    return TenantPortalResult.fromJson({
      'property': {
        'name': 'Nhà trọ An Nhiên',
        'address': '28 Nguyễn Văn Cừ, Thành phố Hồ Chí Minh',
      },
      'contract': {
        'id': id,
        'room_code': 'VIP6',
        'start_date': '2026-01-01',
        'end_date': '2027-12-31',
        'monthly_rent': showBilling ? 2500000 : null,
        'status': 'active',
      },
      'settings': {'show_billing': showBilling, 'allow_requests': true},
      'tenants': [
        {'full_name': 'Nguyễn Bình', 'is_representative': true},
      ],
      'invoices': showBilling
          ? [
              {
                'id': 'invoice',
                'period_month': '2026-11-01',
                'due_date': '2026-11-30',
                'subtotal': 2750000,
                'previous_balance': 0,
                'total': 2750000,
                'paid_amount': 0,
                'status': 'issued',
                'items': [],
              }
            ]
          : [],
    });
  }

  @override
  Future<TenantPortalExtras> extras(String id) async => payment == null
      ? TenantPortalExtras.empty
      : TenantPortalExtras(payment: payment);
  PaymentInfo? payment;
}

class ReminderFake extends PaymentReminderRepository {
  ReminderFake(this.items)
      : super(SupabaseClient('https://example.invalid', 'k',
            authOptions: const AuthClientOptions(autoRefreshToken: false)));
  final List<TenantPaymentReminder> items;
  final seen = <String>[];
  @override
  Future<List<TenantPaymentReminder>> forTenant(String contractId) async =>
      items;
  @override
  Future<void> markSeen(String contractId, List<String> ids) async =>
      seen.addAll(ids);
}

void main() {
  final capture = GlobalKey();
  setUpAll(() async {
    for (final entry in {
      'Geist': 'assets/fonts/Geist.ttf',
      'MaterialSymbolsOutlined': 'assets/fonts/MaterialSymbolsOutlined.ttf',
    }.entries) {
      await (FontLoader(entry.key)..addFont(rootBundle.load(entry.value)))
          .load();
    }
    final sdk = Platform.environment['FLUTTER_ROOT'];
    if (sdk != null) {
      // Font file name casing differs between platforms' SDK caches.
      final roboto = Directory('$sdk/bin/cache/artifacts/material_fonts')
          .listSync()
          .whereType<File>()
          .firstWhere(
              (file) => file.path.toLowerCase().endsWith('roboto-regular.ttf'));
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(family)
              ..addFont(roboto.readAsBytes().then(ByteData.sublistView)))
            .load();
      }
    }
  });

  Future<void> open(WidgetTester tester, PortalFake fake, Size size,
      {double textScale = 1, ReminderFake? reminders}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tenantPortalRepositoryProvider.overrideWithValue(fake),
        chatRepositoryProvider.overrideWithValue(FakeChat()),
        paymentReminderRepositoryProvider
            .overrideWithValue(reminders ?? ReminderFake(const [])),
        currentUserProvider.overrideWithValue(const User(
          id: 'tenant',
          appMetadata: {'tenant_account': true},
          userMetadata: {},
          phone: '84900000001',
          email: 'binh@example.com',
          aud: 'authenticated',
          createdAt: '2026-01-01',
        )),
        portalRequestHistoryProvider.overrideWith((ref, query) async =>
            const PortalRequestHistory(TenantRequestPage([], 0),
                canSubmit: true)),
      ],
      child: MaterialApp(
        theme: AppTheme.arcticLight,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: RepaintBoundary(key: capture, child: const TenantPortalPage()),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    if (Platform.environment['UPDATE_UI_PREVIEWS'] != '1') return;
    await tester.runAsync(() async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/ui_review/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
      'tenant home and all destinations work on mobile with persistent drafts',
      (tester) async {
    await open(tester, PortalFake(), const Size(390, 844));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('1')),
        findsOneWidget);
    expect(find.text('Phòng VIP6'), findsOneWidget);
    await screenshot(tester, 'tenant_mobile_home');
    await tester.tap(find.text('Hóa đơn').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Tháng 11/2026'), findsWidgets);
    await tester.tap(find.text('Tin nhắn').last);
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('1')),
        findsNothing);
    await tester.enterText(find.byType(TextField), 'Bản nháp chat');
    await tester.pump();
    await screenshot(tester, 'tenant_mobile_chat');
    await tester.tap(find.text('Hỗ trợ').last);
    await tester.pumpAndSettle();
    final description =
        find.widgetWithText(TextFormField, 'Nội dung yêu cầu *');
    await tester.enterText(description, 'Vòi nước bị rò');
    await tester.tap(find.text('Cá nhân').last);
    await tester.pumpAndSettle();
    expect(find.text('Tài khoản của bạn'), findsOneWidget);
    await tester.tap(find.text('Tin nhắn').last);
    await tester.pumpAndSettle();
    expect(find.text('Bản nháp chat'), findsOneWidget);
    await tester.tap(find.text('Hỗ trợ').last);
    await tester.pumpAndSettle();
    expect(find.text('Vòi nước bị rò'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('desktop navigation and room card fit a large readable layout',
      (tester) async {
    await open(tester, PortalFake(), const Size(1366, 900));
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Nhà trọ An Nhiên'), findsWidgets);
    await screenshot(tester, 'tenant_desktop_home');
    await tester.tap(find.text('Hóa đơn').first);
    await tester.pumpAndSettle();
    await screenshot(tester, 'tenant_desktop_invoices');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'chat stays accessible when room details fail and billing respects privacy',
      (tester) async {
    await open(tester, PortalFake()..failDetails = true, const Size(390, 844));
    await tester.tap(find.text('Tin nhắn').last);
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, PortalFake()..showBilling = false, const Size(390, 844),
        textScale: 1.3);
    expect(find.text('Xem hóa đơn và thanh toán'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'a landlord reminder pops up on login with the bill and how to pay',
      (tester) async {
    final reminders = ReminderFake([
      TenantPaymentReminder(
        id: 'reminder',
        invoiceId: 'invoice',
        message: 'Bạn nộp giúp trước ngày 5 nhé',
        createdAt: DateTime(2026, 12, 1, 9, 30),
        periodMonth: DateTime(2026, 11),
        dueDate: DateTime(2026, 11, 30),
        total: 2750000,
        paidAmount: 0,
        remaining: 2750000,
      )
    ]);
    final fake = PortalFake()
      ..payment = const PaymentInfo(
          bankName: 'Vietcombank',
          accountNumber: '0123456789',
          accountHolder: 'NGUYEN VAN A',
          transferNote: '{room} {period}');
    await open(tester, fake, const Size(390, 844), reminders: reminders);
    expect(find.text('Bạn cần thanh toán hóa đơn'), findsOneWidget);
    expect(find.text('“Bạn nộp giúp trước ngày 5 nhé”'), findsOneWidget);
    expect(find.text('0123456789'), findsOneWidget);
    expect(find.text('VIP6 Tháng 11/2026'), findsOneWidget);
    expect(reminders.seen, ['reminder']);
    await screenshot(tester, 'tenant_payment_reminder');
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(find.text('Bạn cần thanh toán hóa đơn'), findsNothing);
    // The reminder stays visible on the home screen until the bill is paid.
    expect(
        find.byKey(const ValueKey('tenant-payment-reminder')), findsOneWidget);
    await tester.tap(find.text('Xem & trả'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thanh toán & gửi biên lai'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HÓA ĐƠN · Phòng VIP6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
