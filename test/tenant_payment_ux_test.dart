import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_invoices_section.dart';

TenantPortalInvoice bill(String id, String status, int paid, int month) =>
    TenantPortalInvoice.fromJson({
      'id': id,
      'period_month': '2026-${month.toString().padLeft(2, '0')}-01',
      'subtotal': 1000000,
      'previous_balance': 0,
      'total': 1000000,
      'paid_amount': paid,
      'status': status,
      'items': [],
    });

Widget app(List<TenantPortalInvoice> invoices, {bool showBilling = true}) =>
    MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: TenantPortalInvoicesSection(
        invoices: invoices,
        showBilling: showBilling,
        roomCode: 'P101',
        propertyName: 'Nhà A',
      ),
    )));

void main() {
  testWidgets(
      'filters include partial debt, exclude drafts and refresh paid invoices',
      (tester) async {
    final invoices = [
      bill('paid', 'paid', 1000000, 8),
      bill('partial', 'partially_paid', 300000, 9),
      bill('overdue', 'overdue', 0, 10),
      bill('issued', 'issued', 0, 11),
      bill('draft', 'draft', 0, 12),
      bill('void', 'void', 0, 7),
    ];
    await tester.pumpWidget(app(invoices));
    expect(find.text('Tất cả (4)'), findsOneWidget);
    expect(find.text('Chưa thanh toán (3)'), findsOneWidget);
    expect(find.text('Đã thanh toán (1)'), findsOneWidget);
    final paidFilter = find.text('Đã thanh toán (1)');
    await tester.ensureVisible(paidFilter);
    await tester.tap(paidFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('paid')), findsOneWidget);
    expect(find.byKey(const ValueKey('partial')), findsNothing);
    final unpaidFilter = find.text('Chưa thanh toán (3)');
    await tester.ensureVisible(unpaidFilter);
    await tester.tap(unpaidFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('partial')), findsOneWidget);
    expect(find.byKey(const ValueKey('paid')), findsNothing);
    await tester.pumpWidget(app([bill('partial', 'paid', 1000000, 9)]));
    await tester.pumpAndSettle();
    expect(find.text('Bạn đã thanh toán hết các hóa đơn.'), findsOneWidget);
    expect(find.text('Đã thanh toán (1)'), findsOneWidget);
  });

  testWidgets(
      'mobile direct payment opens invoice and explains missing bank information',
      (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app([bill('unpaid', 'issued', 0, 11)]));
    final action = find.text('Thanh toán / Gửi minh chứng');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.textContaining('HÓA ĐƠN · Phòng P101'), findsOneWidget);
    expect(find.text('Thông tin số tài khoản'), findsNothing);
    expect(find.textContaining('Chủ trọ chưa cung cấp thông tin chuyển khoản.'),
        findsOneWidget);
    expect(find.text('Tải ảnh biên lai lên'), findsOneWidget);
    await tester.ensureVisible(find.text('Tiền mặt'));
    await tester.tap(find.text('Tiền mặt'));
    await tester.pumpAndSettle();
    expect(find.text('Tải ảnh biên lai lên'), findsNothing);
    expect(find.textContaining('Chủ trọ chưa cung cấp thông tin chuyển khoản.'),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden billing reveals neither invoice totals nor filters',
      (tester) async {
    await tester
        .pumpWidget(app([bill('hidden', 'issued', 0, 11)], showBilling: false));
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('Còn cần thanh toán:'), findsNothing);
    expect(find.text('Thanh toán / Gửi minh chứng'), findsNothing);
  });
}
