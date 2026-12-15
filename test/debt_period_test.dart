import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/domain/invoice.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/billing_page.dart';
import 'package:quan_li_nha_tro/features/members/application/member_providers.dart';
import 'package:quan_li_nha_tro/features/payments/application/payment_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';

void main() {
  testWidgets(
      'changing billing month replaces debt invoices, totals and empty states',
      (tester) async {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month, 1),
        previous = DateTime(now.year, now.month - 1, 1);
    InvoiceView inv(DateTime p) => InvoiceView(
        id: '${p.year}-${p.month}',
        contractId: 'c',
        roomId: 'r',
        roomCode: p == current ? 'CURRENT-ROOM' : 'PREVIOUS-ROOM',
        periodMonth: p,
        subtotal: p == current ? 500 : 200,
        previousBalance: 0,
        total: p == current ? 500 : 200,
        paidAmount: 0,
        status: InvoiceStatus.issued,
        items: const []);
    final property = Property.fromJson({
      'id': 'p',
      'name': 'Test',
      'owner_id': 'u',
      'created_at': '2026-01-01',
      'default_billing_day': 1,
      'default_due_day': 10,
      'currency': 'VND'
    });
    await tester.pumpWidget(ProviderScope(overrides: [
      currentPropertyProvider.overrideWithValue(property),
      canManageProvider.overrideWithValue(false),
      contractsProvider.overrideWith((ref) async => []),
      meterReadingsProvider.overrideWith((ref, p) async => []),
      invoicesForPeriodProvider.overrideWith(
          (ref, p) async => p == current || p == previous ? [inv(p)] : []),
      outstandingInvoicesProvider
          .overrideWith((ref) async => [inv(current), inv(previous)]),
      paymentsForInvoiceProvider.overrideWith((ref, id) async => []),
    ], child: const MaterialApp(home: BillingPage())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Công nợ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CURRENT-ROOM'), findsOneWidget);
    expect(find.textContaining('PREVIOUS-ROOM'), findsNothing);
    expect(find.textContaining('500đ'), findsWidgets);
    await tester.tap(find.byIcon(AppIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('PREVIOUS-ROOM'), findsOneWidget);
    expect(find.textContaining('CURRENT-ROOM'), findsNothing);
    expect(find.textContaining('500đ'), findsNothing);
    expect(find.textContaining('200đ'), findsWidgets);
    await tester.tap(find.byIcon(AppIcons.chevronLeft).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Không có công nợ trong tháng'), findsOneWidget);
    expect(find.textContaining('PREVIOUS-ROOM'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
