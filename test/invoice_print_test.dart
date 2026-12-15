import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/data/invoice_html_builder.dart';
import 'package:quan_li_nha_tro/features/billing/domain/invoice.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';

void main() {
  InvoiceView buildInvoice({int previousBalance = 0}) {
    return InvoiceView(
      id: 'inv-1',
      contractId: 'c-1',
      roomId: 'r-1',
      roomCode: 'P101',
      periodMonth: DateTime(2026, 10, 1),
      issueDate: DateTime(2026, 10, 1),
      dueDate: DateTime(2026, 10, 10),
      subtotal: 1500000,
      previousBalance: previousBalance,
      total: 1500000,
      paidAmount: 0,
      status: InvoiceStatus.issued,
      items: const [
        InvoiceItem(
          id: 'i-1',
          itemType: InvoiceItemType.rent,
          description: 'Tiền thuê phòng',
          quantity: 1,
          unitPrice: 1500000,
          amount: 1500000,
        ),
      ],
    );
  }

  Property buildProperty({String? address}) {
    return Property(
      id: 'p-1',
      name: 'Nhà trọ Ánh Dương',
      address: address,
      ownerId: 'u-1',
      defaultBillingDay: 1,
      defaultDueDay: 10,
      currency: 'VND',
      createdAt: DateTime(2026),
      tenantPortalShowBilling: true,
      tenantPortalAllowRequests: true,
      waterBillingMethod: WaterBillingMethod.perM3,
    );
  }

  test('buildInvoiceHtml includes property name, room code and total', () {
    final html = buildInvoiceHtml(
      invoice: buildInvoice(),
      property: buildProperty(),
    );
    expect(html, contains('Nhà trọ Ánh Dương'));
    expect(html, contains('P101'));
    expect(html, contains('1.500.000đ'));
    expect(html, contains('window.print()'));
  });

  test('buildInvoiceHtml omits address block when property has no address', () {
    final html = buildInvoiceHtml(
      invoice: buildInvoice(),
      property: buildProperty(),
    );
    expect(html.contains('<p>null</p>'), isFalse);
  });

  test('buildInvoiceHtml includes address when present', () {
    final html = buildInvoiceHtml(
      invoice: buildInvoice(),
      property: buildProperty(address: '123 Lê Lợi, Q.1'),
    );
    expect(html, contains('123 Lê Lợi, Q.1'));
  });

  test('buildInvoiceHtml shows previous-balance row only when non-zero', () {
    final withBalance = buildInvoiceHtml(
      invoice: buildInvoice(previousBalance: 200000),
      property: buildProperty(),
    );
    expect(withBalance, contains('Dư nợ kỳ trước'));

    final withoutBalance = buildInvoiceHtml(
      invoice: buildInvoice(),
      property: buildProperty(),
    );
    expect(withoutBalance.contains('Dư nợ kỳ trước'), isFalse);
  });

  test('buildInvoiceHtml escapes HTML-sensitive characters in description', () {
    final invoice = InvoiceView(
      id: 'inv-2',
      contractId: 'c-1',
      roomId: 'r-1',
      roomCode: 'P<1>',
      periodMonth: DateTime(2026, 10, 1),
      subtotal: 100,
      previousBalance: 0,
      total: 100,
      paidAmount: 0,
      status: InvoiceStatus.draft,
      items: const [
        InvoiceItem(
          id: 'i-1',
          itemType: InvoiceItemType.other,
          description: 'A & B <script>',
          quantity: 1,
          unitPrice: 100,
          amount: 100,
        ),
      ],
    );
    final html = buildInvoiceHtml(invoice: invoice, property: buildProperty());
    expect(html.contains('<script>'), isFalse);
    expect(html, contains('&amp; B &lt;script&gt;'));
    expect(html, contains('P&lt;1&gt;'));
  });

  test('buildInvoiceHtml includes tenant names when provided', () {
    final html = buildInvoiceHtml(
      invoice: buildInvoice(),
      property: buildProperty(),
      tenantNames: 'Nguyễn Văn A, Trần Thị B',
    );
    expect(html, contains('Nguyễn Văn A, Trần Thị B'));
  });
}
