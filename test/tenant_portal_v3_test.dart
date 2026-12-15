import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/data/invoice_html_builder.dart';
import 'package:quan_li_nha_tro/features/billing/domain/payment_info.dart';
import 'package:quan_li_nha_tro/features/contract_templates/domain/contract_template_renderer.dart';
import 'package:quan_li_nha_tro/features/properties/presentation/payment_info_dialog.dart';
import 'package:quan_li_nha_tro/features/rooms/data/picked_image.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/portal_alerts.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_data.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/domain/tenant_portal_extras.dart';
import 'package:quan_li_nha_tro/features/tenant_portal/presentation/widgets/tenant_invoice_dialog.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';

const _png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';

TenantPortalInvoice invoice(
        {required String status,
        DateTime? due,
        DateTime? issued,
        int total = 1000000,
        int paid = 0}) =>
    TenantPortalInvoice.fromJson({
      'id': 'i1',
      'period_month': '2026-11-01',
      'issue_date': issued?.toIso8601String().split('T').first,
      'due_date': due?.toIso8601String().split('T').first,
      'subtotal': total,
      'previous_balance': 0,
      'total': total,
      'paid_amount': paid,
      'status': status,
      'items': [
        {
          'item_type': 'rent',
          'description': 'Tiền thuê <b>',
          'quantity': 1,
          'unit_price': total,
          'amount': total
        }
      ],
    });

TenantPortalContract contractEnding(DateTime? end,
        {ContractStatus status = ContractStatus.active}) =>
    TenantPortalContract(
      id: 'c',
      roomCode: 'VIP6',
      startDate: DateTime(2026, 1, 1),
      endDate: end,
      status: status,
    );

void main() {
  test('oversized QR is prepared within the payment upload limit', () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    final oversized = Uint8List(maxQrBytes + 1)..setAll(0, png);
    final result = await preparePaymentQr(PickedImage(
      bytes: oversized,
      filename: 'qr.png',
      mimeType: 'image/png',
    ));
    expect(result, startsWith('data:image/png;base64,'));
    expect(PaymentInfo(qrImage: result).qrBytes!.length,
        lessThanOrEqualTo(maxQrBytes));
  });
  final today = DateTime(2026, 11, 12);

  group('portal alerts', () {
    test('overdue, due soon and brand-new invoices are told apart', () {
      final alerts = buildPortalAlerts(
        today: today,
        contract: contractEnding(null),
        invoices: [
          invoice(status: 'overdue', due: DateTime(2026, 11, 2)),
          invoice(status: 'issued', due: DateTime(2026, 11, 14)),
          invoice(
              status: 'issued',
              issued: DateTime(2026, 11, 10),
              due: DateTime(2026, 11, 30)),
          invoice(status: 'paid', due: DateTime(2026, 11, 1), paid: 1000000),
        ],
      );
      expect(alerts.map((a) => a.level), [
        PortalAlertLevel.danger,
        PortalAlertLevel.warning,
        PortalAlertLevel.info,
      ]);
      expect(alerts[0].message, contains('quá hạn 10 ngày'));
      expect(alerts[1].message, contains('sau 2 ngày'));
    });

    test('billing hidden produces no money alerts', () {
      expect(
          buildPortalAlerts(
              today: today,
              contract: contractEnding(null),
              showBilling: false,
              invoices: [
                invoice(status: 'overdue', due: DateTime(2026, 11, 1))
              ]),
          isEmpty);
    });

    test('contract expiry warns within 30 days and mentions a pending request',
        () {
      final soon = buildPortalAlerts(
          today: today,
          invoices: const [],
          contract: contractEnding(DateTime(2026, 11, 30)));
      expect(soon.single.level, PortalAlertLevel.warning);
      expect(soon.single.message, contains('gia hạn trong mục Cá nhân'));
      final pending = buildPortalAlerts(
          today: today,
          invoices: const [],
          contract: contractEnding(DateTime(2026, 11, 15)),
          renewal: const PortalRenewal(id: 'r', months: 6, status: 'pending'));
      expect(pending.single.level, PortalAlertLevel.danger);
      expect(pending.single.message, contains('đang chờ chủ trọ'));
      expect(
          buildPortalAlerts(
              today: today,
              invoices: const [],
              contract: contractEnding(DateTime(2027, 3, 1))),
          isEmpty);
      expect(
          buildPortalAlerts(
              today: today,
              invoices: const [],
              contract: contractEnding(DateTime(2026, 11, 15),
                  status: ContractStatus.ended)),
          isEmpty);
    });
  });

  group('payment info', () {
    test('parses, decodes the QR and fills the transfer note', () {
      final info = PaymentInfo.fromJson({
        'bank_name': ' VCB ',
        'account_number': '0123',
        'transfer_note': 'Phong {room} {period}',
        'qr_image': _png,
        'account_holder': '',
      });
      expect(info.bankName, 'VCB');
      expect(info.accountHolder, isNull);
      expect(info.qrBytes, isA<Uint8List>());
      expect(info.transferContent(roomCode: 'VIP6', period: 'Tháng 11/2026'),
          'Phong VIP6 Tháng 11/2026');
      expect(PaymentInfo.fromJson(null).isEmpty, isTrue);
      expect(
          PaymentInfo.fromJson({'qr_image': 'data:image/png;base64,@@@'})
              .qrBytes,
          isNull);
    });

    test('invoice html shows bank block and QR and escapes user text', () {
      final view = portalInvoiceToView(
          invoice(status: 'issued', due: DateTime(2026, 11, 30)), 'VIP6');
      final html = buildInvoiceHtmlFromParts(
        invoice: view,
        propertyName: 'Nhà <A>',
        payment: const PaymentInfo(
            bankName: 'VCB',
            accountNumber: '0123456789',
            transferNote: 'Phong {room}',
            qrImage: _png),
      );
      expect(html, contains('Thông tin thanh toán'));
      expect(html, contains('0123456789'));
      expect(html, contains('Phong VIP6'));
      expect(html, contains('<img src="$_png"'));
      expect(html, contains('Nhà &lt;A&gt;'));
      expect(html, contains('Tiền thuê &lt;b&gt;'));
      expect(
          buildInvoiceHtmlFromParts(
              invoice: view, propertyName: 'X', payment: null),
          isNot(contains('Thông tin thanh toán')));
    });
  });

  test('equal split rounds up and never divides by less than one', () {
    expect(equalShare(1000000, 2), 500000);
    expect(equalShare(1000001, 2), 500001);
    expect(equalShare(900, 0), 900);
  });

  test('QR upload accepts small images only and builds a data URL', () {
    PickedImage image(int size, String mime) => PickedImage(
        bytes: Uint8List(size)..fillRange(0, size, 1),
        filename: 'q',
        mimeType: mime);
    expect(qrDataUrl(image(10, 'image/png')),
        'data:image/png;base64,${base64Encode(Uint8List(10)..fillRange(0, 10, 1))}');
    expect(() => qrDataUrl(image(maxQrBytes + 1, 'image/png')),
        throwsFormatException);
    expect(() => qrDataUrl(image(10, 'image/gif')), throwsFormatException);
    expect(() => qrDataUrl(image(0, 'image/png')), throwsFormatException);
  });

  test('extras parse assets, handover, occupants and renewal', () {
    final x = TenantPortalExtras.fromJson({
      'payment': {'account_number': '9'},
      'occupants': [
        {'full_name': 'Binh', 'is_representative': true},
        {'full_name': 'Lan', 'is_representative': false}
      ],
      'assets': [
        {'name': 'Điều hòa', 'quantity': 1, 'condition': 'damaged'}
      ],
      'handover': [
        {
          'type': 'check_out',
          'date': '2026-11-01',
          'compensation_amount': 500000,
          'items': [
            {'asset_name': 'Tủ', 'condition': 'worn'}
          ]
        }
      ],
      'contract_template': 'Mẫu',
      'renewal': {
        'id': 'r',
        'months': 6,
        'status': 'declined',
        'response': 'Chưa'
      },
    });
    expect(x.payment!.accountNumber, '9');
    expect(x.occupants.length, 2);
    expect(assetConditionLabel(x.assets.single.condition), 'Hư hỏng');
    expect(x.handover.single.typeLabel, 'Trả phòng');
    expect(x.handover.single.items.single.assetName, 'Tủ');
    expect(x.renewal!.isPending, isFalse);
    expect(TenantPortalExtras.fromJson({}).occupants, isEmpty);
  });

  test('contract renderer fills plain values and blanks hidden money', () {
    final text = ContractTemplateRenderer.renderValues(
      template:
          '{{tenant_name}}|{{room_code}}|{{monthly_rent}}|{{deposit_amount}}|{{end_date}}',
      tenantName: 'Binh, Lan',
      roomCode: 'VIP6',
      monthlyRent: 1500000,
      depositAmount: null,
      startDate: DateTime(2026, 1, 1),
      endDate: null,
      propertyName: 'N',
    );
    expect(text, startsWith('Binh, Lan|VIP6|1.500.000 đ|…'));
  });
}
