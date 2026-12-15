import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/payments/domain/payment.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';

void main() {
  group('DepositStatus', () {
    test('fromDb parses mỗi giá trị enum Postgres đúng', () {
      expect(DepositStatus.fromDb('held'), DepositStatus.held);
      expect(
        DepositStatus.fromDb('partially_refunded'),
        DepositStatus.partiallyRefunded,
      );
      expect(DepositStatus.fromDb('refunded'), DepositStatus.refunded);
    });

    test('fromDb rơi về held khi giá trị lạ/không nhận diện được', () {
      expect(DepositStatus.fromDb('unknown'), DepositStatus.held);
    });
  });

  group('PaymentKind', () {
    test('fromDb parses mỗi giá trị enum Postgres đúng', () {
      expect(PaymentKind.fromDb('invoice'), PaymentKind.invoice);
      expect(PaymentKind.fromDb('deposit'), PaymentKind.deposit);
      expect(
        PaymentKind.fromDb('deposit_refund'),
        PaymentKind.depositRefund,
      );
      expect(PaymentKind.fromDb('other'), PaymentKind.other);
    });

    test('fromDb rơi về other khi giá trị lạ/không nhận diện được', () {
      expect(PaymentKind.fromDb('unknown'), PaymentKind.other);
    });
  });

  group('Payment.fromJson', () {
    test('parse đúng kind = deposit_refund và các trường còn lại', () {
      final payment = Payment.fromJson({
        'id': 'pay1',
        'invoice_id': null,
        'contract_id': 'c1',
        'kind': 'deposit_refund',
        'amount': 500000,
        'method': 'bank_transfer',
        'paid_at': '2026-02-01T00:00:00Z',
        'reference': 'Hoàn cọc khi trả phòng',
      });

      expect(payment.kind, PaymentKind.depositRefund);
      expect(payment.invoiceId, isNull);
      expect(payment.contractId, 'c1');
      expect(payment.amount, 500000);
      expect(payment.method, PaymentMethod.bankTransfer);
      expect(payment.reference, 'Hoàn cọc khi trả phòng');
    });

    test('kind mặc định other khi thiếu trong JSON', () {
      final payment = Payment.fromJson({
        'id': 'pay1',
        'contract_id': 'c1',
        'amount': 100000,
        'method': 'cash',
        'paid_at': '2026-02-01T00:00:00Z',
      });

      expect(payment.kind, PaymentKind.other);
    });
  });

  group('ContractView.fromJson — deposit_status', () {
    Map<String, dynamic> baseJson({String? depositStatus}) => {
          'id': 'c1',
          'room_id': 'r1',
          'start_date': '2026-01-01',
          'monthly_rent': 3000000,
          'deposit_amount': 3000000,
          'status': 'active',
          if (depositStatus != null) 'deposit_status': depositStatus,
        };

    test('parse đúng deposit_status = partially_refunded', () {
      final contract = ContractView.fromJson(
        baseJson(depositStatus: 'partially_refunded'),
      );
      expect(contract.depositStatus, DepositStatus.partiallyRefunded);
    });

    test('deposit_status mặc định held khi thiếu trong JSON', () {
      final contract = ContractView.fromJson(baseJson());
      expect(contract.depositStatus, DepositStatus.held);
    });
  });
}
