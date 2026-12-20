import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';
import 'package:quan_li_nha_tro/features/expenses/domain/expense.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/rooms/application/room_providers.dart';
import 'package:quan_li_nha_tro/features/reports/application/report_providers.dart';
import 'package:quan_li_nha_tro/features/reports/domain/profit_report.dart';
import 'package:quan_li_nha_tro/features/reports/presentation/profit_section.dart';

void main() {
  testWidgets('profit section shows billed, collected, profit and occupancy',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <int>[];
    ProfitReport report(int months) => ProfitReport(
          months: [
            for (var i = 0; i < months; i++)
              ProfitMonth(
                month: DateTime(2026, 12 - months + 1 + i),
                billed: 5000000,
                collected: i == months - 1 ? 1000000 : 5000000,
                expense: 1500000,
                occupiedRooms: 3,
                totalRooms: 4,
              ),
          ],
          expenseByCategory: const [
            MapEntry(ExpenseCategory.repair, 6000000),
            MapEntry(ExpenseCategory.internet, 3000000),
          ],
        );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        profitReportProvider.overrideWith((ref, months) async {
          asked.add(months);
          return report(months);
        }),
      ],
      child: MaterialApp(
          theme: AppTheme.arcticLight,
          home: const Scaffold(
              body: SingleChildScrollView(child: ProfitSection()))),
    ));
    await tester.pumpAndSettle();
    expect(asked, [6]);
    expect(find.text('T7/2026'), findsOneWidget);
    expect(
        find.text('-500.000đ'), findsOneWidget); // tháng 12: thu 1tr, chi 1,5tr
    expect(find.text('75% (3/4)'), findsNWidgets(6));
    expect(find.text('30.000.000đ'), findsOneWidget); // phải thu 6 tháng
    expect(find.text('Sửa chữa, bảo trì'), findsOneWidget);
    expect(
        find.textContaining('Còn 4.000.000đ hóa đơn chưa thu'), findsOneWidget);
    await tester.tap(find.text('12 tháng'));
    await tester.pumpAndSettle();
    expect(asked, [6, 12]);
    expect(find.text('T1/2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('excel export waits for the 12-month report', (tester) async {
    var loads = 0;
    final property = Property(
      id: 'p',
      name: 'Nhà A',
      ownerId: 'u',
      defaultBillingDay: 1,
      defaultDueDay: 10,
      currency: 'VND',
      createdAt: DateTime(2026),
      tenantPortalShowBilling: true,
      tenantPortalAllowRequests: true,
      waterBillingMethod: WaterBillingMethod.perM3,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentPropertyProvider.overrideWithValue(property),
        roomsProvider.overrideWith((ref) async => []),
        dashboardStatsProvider.overrideWith((ref) async =>
            const DashboardStats(revenueThisMonth: 0, outstandingDebt: 0)),
        profitReportProvider.overrideWith((ref, months) async {
          loads++;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return const ProfitReport(months: [], expenseByCategory: []);
        }),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
                onPressed: () => exportReportExcel(context, ref),
                child: const Text('Xuất')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Xuất'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(loads, 1);
    // Trong môi trường test (không phải web) báo rõ thay vì báo lỗi.
    expect(find.text('Xuất file chỉ hỗ trợ trên bản web.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
