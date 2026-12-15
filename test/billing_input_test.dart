import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/presentation/billing_page.dart';
import 'package:quan_li_nha_tro/features/billing/application/billing_providers.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_reading.dart';
import 'package:quan_li_nha_tro/features/billing/domain/meter_type.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/tenants/application/contract_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';

void main() {
  Future<void> mount(WidgetTester tester) async {
    final property = Property(
      id: 'p',
      name: 'Test',
      ownerId: 'u',
      defaultBillingDay: 1,
      defaultDueDay: 10,
      currency: 'VND',
      createdAt: DateTime(2026),
      tenantPortalShowBilling: true,
      tenantPortalAllowRequests: true,
      waterBillingMethod: WaterBillingMethod.perM3,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentPropertyProvider.overrideWithValue(property),
          contractsProvider.overrideWith(
            (ref) async => [
              ContractView(
                id: 'c',
                roomId: 'r',
                roomCode: 'P1',
                startDate: DateTime(2026),
                monthlyRent: 1000,
                depositAmount: 0,
                depositStatus: DepositStatus.held,
                status: ContractStatus.active,
                tenants: [],
              ),
            ],
          ),
          meterReadingsProvider.overrideWith(
            (ref, period) async => [
              MeterReading(
                id: 'e',
                roomId: 'r',
                meterType: MeterType.electricity,
                periodMonth: period,
                readingValue: period.month * 100,
              ),
              MeterReading(
                id: 'w',
                roomId: 'r',
                meterType: MeterType.water,
                periodMonth: period,
                readingValue: period.month * 10,
              ),
            ],
          ),
          invoicesForPeriodProvider.overrideWith((ref, period) async => []),
          outstandingInvoicesProvider.overrideWith((ref) async => []),
        ],
        child: const MaterialApp(home: BillingPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'typing 12 and backspace does not duplicate digits in either meter field',
    (tester) async {
      await mount(tester);
      for (var i = 0; i < 2; i++) {
        final field = find.byType(TextField).at(i);
        await tester.tap(field);
        await tester.enterText(field, '');
        for (final text in ['1', '12', '1', '', '12']) {
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await tester.pump();
          expect(tester.widget<TextField>(field).controller!.text, text);
          expect(
            tester.widget<TextField>(field).controller!.selection.baseOffset,
            text.length,
          );
        }
      }
    },
  );

  testWidgets('returning to a cached month shows that months readings', (
    tester,
  ) async {
    await mount(tester);
    final month = DateTime.now().month;
    String electricity() =>
        tester.widget<TextField>(find.byType(TextField).first).controller!.text;
    expect(electricity(), '${month * 100}.0');
    await tester.tap(find.byIcon(AppIcons.chevronRight));
    await tester.pumpAndSettle();
    final next = month == 12 ? 1 : month + 1;
    expect(electricity(), '${next * 100}.0');
    await tester.tap(find.byIcon(AppIcons.chevronLeft));
    await tester.pumpAndSettle();
    expect(electricity(), '${month * 100}.0');
  });
}
