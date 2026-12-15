import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/domain/invoice.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_portal_meter_readings_section.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';

void main() {
  testWidgets('limited meter history explains the six-period limit', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TenantPortalMeterReadingsSection(
            readings: [],
            showBilling: true,
            historyLimited: true,
          ),
        ),
      ),
    );
    expect(
      find.textContaining('Hiện lịch sử chỉ hiển thị tối đa 6 kỳ gần nhất'),
      findsOneWidget,
    );
  });

  group('TenantPortalResult.fromJson', () {
    final sampleJson = {
      'contract': {
        'id': 'c-1',
        'room_code': 'P101',
        'start_date': '2026-01-01',
        'end_date': null,
        'monthly_rent': 2000000,
        'deposit_amount': 4000000,
        'deposit_status': 'partially_refunded',
        'status': 'active',
      },
      'tenants': [
        {'full_name': 'Nguyễn Văn A', 'is_representative': true},
        {'full_name': 'Trần Thị B', 'is_representative': false},
      ],
      'invoices': [
        {
          'id': 'inv-1',
          'period_month': '2026-10-01',
          'issue_date': '2026-10-01',
          'due_date': '2026-10-10',
          'subtotal': 2000000,
          'previous_balance': 0,
          'total': 2000000,
          'paid_amount': 500000,
          'status': 'partially_paid',
          'items': [
            {
              'item_type': 'rent',
              'description': 'Tiền thuê phòng',
              'quantity': 1,
              'unit_price': 2000000,
              'amount': 2000000,
            },
          ],
        },
      ],
    };

    test('parses contract summary correctly', () {
      final result = TenantPortalResult.fromJson(sampleJson);
      expect(result.contract.roomCode, 'P101');
      expect(result.contract.monthlyRent, 2000000);
      expect(result.contract.depositStatus, DepositStatus.partiallyRefunded);
      expect(result.contract.status, ContractStatus.active);
      expect(result.contract.endDate, isNull);
    });

    test('parses tenants list', () {
      final result = TenantPortalResult.fromJson(sampleJson);
      expect(result.tenants, hasLength(2));
      expect(result.tenants.first.fullName, 'Nguyễn Văn A');
      expect(result.tenants.first.isRepresentative, isTrue);
    });

    test('parses invoices with items and computes remaining', () {
      final result = TenantPortalResult.fromJson(sampleJson);
      expect(result.invoices, hasLength(1));
      final invoice = result.invoices.first;
      expect(invoice.status, InvoiceStatus.partiallyPaid);
      expect(invoice.remaining, 1500000);
      expect(invoice.items, hasLength(1));
      expect(invoice.items.first.itemType, InvoiceItemType.rent);
    });

    test('defaults missing tenants/invoices lists to empty', () {
      final json = Map<String, dynamic>.from(sampleJson)
        ..remove('tenants')
        ..remove('invoices');
      final result = TenantPortalResult.fromJson(json);
      expect(result.tenants, isEmpty);
      expect(result.invoices, isEmpty);
      expect(result.meterHistoryLimited, isFalse);
    });

    test('preserves the limited meter history flag from lookup response', () {
      final json = Map<String, dynamic>.from(sampleJson)
        ..['meter_history_limited'] = true;
      expect(
        TenantPortalResult.fromJson(json).meterHistoryLimited,
        isTrue,
      );
    });

    test(
      'missing deposit status remains hidden when not returned by the portal',
      () {
        final contractJson = Map<String, dynamic>.from(
          sampleJson['contract'] as Map<String, dynamic>,
        )..remove('deposit_status');
        final contract = TenantPortalContract.fromJson(contractJson);
        expect(contract.depositStatus, isNull);
      },
    );
  });
}
