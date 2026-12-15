import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_info.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_invoice_timing.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_debt_banner.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_invoice_comparison.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_invoices_section.dart';

TenantPortalInvoice invoice(String id,
        {DateTime? due,
        String status = 'issued',
        int paid = 0,
        DateTime? period,
        int total = 1000000,
        List<Map<String, dynamic>> items = const []}) =>
    TenantPortalInvoice.fromJson({
      'id': id,
      'period_month': (period ?? DateTime(2026, 12)).toIso8601String(),
      'due_date': due?.toIso8601String(),
      'subtotal': total,
      'previous_balance': 300000,
      'total': total,
      'paid_amount': paid,
      'status': status,
      'items': items,
    });

const qr =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==';

void main() {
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
          .firstWhere((file) =>
              file.path.toLowerCase().endsWith('roboto-regular.ttf'));
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(family)
              ..addFont(roboto.readAsBytes().then(ByteData.sublistView)))
            .load();
      }
    }
  });
  final today = DateTime(2026, 11, 20, 23, 50);
  test('due dates compare calendar days, including the last minute of today',
      () {
    expect(invoice('today', due: DateTime(2026, 11, 20)).timing(today),
        TenantInvoiceTiming.dueToday);
    expect(invoice('old', due: DateTime(2026, 11, 19)).timing(today),
        TenantInvoiceTiming.overdue);
    expect(invoice('early', due: DateTime(2026, 12, 5)).timing(today),
        TenantInvoiceTiming.upcoming);
    expect(invoice('no-date').timing(today), TenantInvoiceTiming.undated);
  });
  test('published future invoices allow full or partial early payments', () {
    expect(invoice('early', due: DateTime(2026, 12, 5)).canPay, isTrue);
    final partial = invoice('partial',
        due: DateTime(2026, 12, 5), status: 'partially_paid', paid: 400000);
    expect(partial.canPay, isTrue);
    expect(partial.remaining, 600000);
    expect(partial.timing(today), TenantInvoiceTiming.upcoming);
    expect(invoice('draft', status: 'draft').canPay, isFalse);
    expect(invoice('void', status: 'void').canPay, isFalse);
    expect(invoice('paid', status: 'paid', paid: 1000000).canPay, isFalse);
  });
  test('overdue debt is prioritized over newer future invoices', () {
    final bills = [
      invoice('future', due: DateTime(2026, 12, 5)),
      invoice('paid', status: 'paid', paid: 1000000),
      invoice('due', due: DateTime(2026, 11, 20)),
      invoice('overdue',
          due: DateTime(2026, 11, 10), period: DateTime(2026, 10)),
    ]..sort((a, b) => compareTenantInvoices(a, b, today));
    expect(bills.map((b) => b.id), ['overdue', 'due', 'future', 'paid']);
  });

  testWidgets(
      'future invoice payment opens QR directly and supports cash on mobile',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: MaterialApp(
            theme: AppTheme.arcticLight,
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: SingleChildScrollView(
                  child: TenantPortalInvoicesSection(
                invoices: [
                  invoice('early',
                      due: DateTime.now().add(const Duration(days: 30)),
                      status: 'partially_paid',
                      paid: 400000),
                  invoice('old',
                      due: DateTime.now().subtract(const Duration(days: 10))),
                  invoice('draft', status: 'draft'),
                ],
                showBilling: true,
                propertyName: 'Nhà A',
                roomCode: 'P101',
                payment: const PaymentInfo(
                    bankName: 'VCB',
                    accountNumber: '0123456789',
                    accountHolder: 'NGUYEN VAN A',
                    transferNote: 'Phong {room} {period}',
                    qrImage: qr),
              )),
            ))));
    await tester.pumpAndSettle();
    expect(find.text('Chưa đến hạn (1)'), findsOneWidget);
    expect(find.byKey(const ValueKey('draft')), findsNothing);
    await tester.ensureVisible(find.text('Chưa đến hạn (1)'));
    await tester.tap(find.text('Chưa đến hạn (1)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('old')), findsNothing);
    final pay = find.text('Thanh toán sớm');
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('Thông tin số tài khoản'), findsOneWidget);
    expect(find.text('Số tài khoản: 0123456789'), findsOneWidget);
    expect(find.text('Số tiền cần chuyển'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('Thanh toán sớm là tùy chọn.'), findsOneWidget);
    expect(find.text('Tải ảnh biên lai lên'), findsOneWidget);
    await tester.ensureVisible(find.text('Phóng to QR'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Review the actual rendered payment dialog, including QR and mobile actions.
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/ui_review/early_payment_mobile.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    await tester.ensureVisible(find.text('Tiền mặt'));
    await tester.tap(find.text('Tiền mặt'));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin số tài khoản'), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Tải ảnh biên lai lên'), findsNothing);
    await tester.tap(find.byTooltip('Tùy chọn hóa đơn'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử biên lai'), findsOneWidget);
    expect(find.text('In / Lưu PDF'), findsOneWidget);
    expect(find.text('Tải ảnh hóa đơn về'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'banner distinguishes future invoices from due debt and ignores drafts',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TenantPortalDebtBanner(invoices: [
      invoice('future', due: DateTime.now().add(const Duration(days: 20))),
      invoice('draft', status: 'draft')
    ], showBilling: true))));
    expect(find.textContaining('Chưa có hóa đơn đến hạn.'), findsOneWidget);
    expect(find.textContaining('Có thể thanh toán sớm:'), findsOneWidget);
    expect(find.textContaining('Bạn còn nợ'), findsNothing);
  });

  testWidgets('comparison shows item and total changes without old debt',
      (tester) async {
    Map<String, dynamic> item(String type, String description, int amount) => {
          'item_type': type,
          'description': description,
          'quantity': 1,
          'unit_price': amount,
          'amount': amount,
        };

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.arcticLight,
      home: Scaffold(
        body: SingleChildScrollView(
          child: TenantPortalInvoiceComparison(invoices: [
            invoice(
              'october',
              period: DateTime(2026, 10),
              total: 230000,
              items: [
                item('electricity', 'Điện', 100000),
                item('water', 'Nước', 40000),
                item('service', 'Internet', 80000),
                item('service', 'Gửi xe', 10000),
              ],
            ),
            invoice(
              'november',
              period: DateTime(2026, 11),
              total: 265000,
              items: [
                item('electricity', 'Điện', 130000),
                item('water', 'Nước', 35000),
                item('service', 'Internet', 80000),
                item('service', 'Giặt ủi', 20000),
              ],
            ),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Biểu đồ chi phí theo tháng'), findsOneWidget);
    expect(find.text('Tiền điện'), findsAtLeastNWidgets(2));
    expect(find.text('Tiền nước'), findsAtLeastNWidgets(2));
    expect(find.text('Tiền điện'), findsAtLeastNWidgets(2));
    expect(find.text('Tiền nước'), findsAtLeastNWidgets(2));
    expect(find.text('Dịch vụ • Internet'), findsOneWidget);
    expect(find.text('Dịch vụ • Giặt ủi'), findsOneWidget);
    expect(find.text('Dịch vụ • Gửi xe'), findsOneWidget);
    expect(find.text('+30.000đ'), findsOneWidget);
    expect(find.text('-5.000đ'), findsOneWidget);
    expect(find.text('-10.000đ'), findsOneWidget);
    expect(find.text('+35.000đ'), findsOneWidget);
    expect(find.textContaining('không cộng nợ cũ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comparison requires the immediately preceding month',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.arcticLight,
      home: Scaffold(
        body: TenantPortalInvoiceComparison(invoices: [
          invoice('october', period: DateTime(2026, 10)),
          invoice('december', period: DateTime(2026, 12)),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Chưa có hóa đơn của tháng 11/2026'),
        findsOneWidget);
    expect(find.text('Khoản mục'), findsOneWidget);
    expect(find.text('T11/2026'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoice section explains comparison when no bills are issued',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.arcticLight,
      home: const Scaffold(
        body: SingleChildScrollView(
          child: TenantPortalInvoicesSection(
            invoices: [],
            showBilling: true,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('So sánh hóa đơn với tháng trước'), findsOneWidget);
    expect(
      find.text('Chưa có hóa đơn đã phát hành để hiển thị bảng so sánh.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('paid invoices have no early payment or payment methods',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: TenantPortalInvoicesSection(
                    invoices: [invoice('paid', status: 'paid', paid: 1000000)],
                    showBilling: true)))));
    await tester.ensureVisible(find.text('Xem hóa đơn đã thanh toán'));
    await tester.tap(find.text('Xem hóa đơn đã thanh toán'));
    await tester.pumpAndSettle();
    expect(find.text('Phương thức thanh toán'), findsNothing);
    expect(find.text('Tải ảnh biên lai lên'), findsNothing);
  });
}
