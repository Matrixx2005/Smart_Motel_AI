import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract_expiry.dart';

ContractView contract({
  DateTime? endDate,
  ContractStatus status = ContractStatus.active,
}) =>
    ContractView(
      id: 'c',
      roomId: 'r',
      roomCode: 'P1',
      startDate: DateTime(2026),
      endDate: endDate,
      monthlyRent: 1000000,
      depositAmount: 0,
      depositStatus: DepositStatus.held,
      status: status,
      tenants: [],
    );

void main() {
  final today = DateTime(2026, 10, 29, 23, 59);

  test('calendar days ignore time of day, with inclusive 30-day boundary', () {
    expect(
      contract(endDate: DateTime(2026, 11, 28)).expiryOn(today)!.daysRemaining,
      30,
    );
    expect(
      contract(endDate: DateTime(2026, 11, 28)).expiryOn(today)!.needsAttention,
      isTrue,
    );
    expect(
      contract(endDate: DateTime(2026, 11, 29)).expiryOn(today)!.needsAttention,
      isFalse,
    );
    expect(
      contract(endDate: DateTime(2026, 10, 30)).expiryOn(today)!.label,
      'Còn 1 ngày',
    );
  });
  test('today and overdue get distinct labels', () {
    expect(
      contract(endDate: DateTime(2026, 10, 29)).expiryOn(today)!.label,
      'Hết hạn hôm nay',
    );
    final late = contract(endDate: DateTime(2026, 10, 27)).expiryOn(today)!;
    expect(late.label, 'Quá hạn 2 ngày');
    expect(late.isOverdue, isTrue);
  });
  test('undated and ended contracts are excluded', () {
    expect(contract().expiryOn(today), isNull);
    expect(
      contract(endDate: today, status: ContractStatus.ended).expiryOn(today),
      isNull,
    );
  });
  test('leap day and year boundaries compare calendar dates', () {
    expect(
      contract(
        endDate: DateTime(2028, 3, 1),
      ).expiryOn(DateTime(2028, 2, 28))!.daysRemaining,
      2,
    );
    expect(
      contract(
        endDate: DateTime(2027, 1, 1),
      ).expiryOn(DateTime(2026, 12, 31))!.daysRemaining,
      1,
    );
  });
  test('creation permits null or inclusive end date, rejects earlier date', () {
    expect(contractEndDateError(null, today), isNull);
    expect(contractEndDateError(DateTime(2026, 10, 29), today), isNull);
    expect(contractEndDateError(DateTime(2026, 10, 28), today), isNotNull);
  });
  test('renewal must extend current deadline and be after today', () {
    String? error(DateTime? end, {DateTime? oldEnd}) =>
        contractRenewalDateError(
          endDate: end,
          startDate: DateTime(2026),
          today: today,
          currentEndDate: oldEnd,
        );
    expect(error(null), isNotNull);
    expect(error(DateTime(2026, 10, 29)), isNotNull);
    expect(
      error(DateTime(2026, 11, 1), oldEnd: DateTime(2026, 11, 1)),
      isNotNull,
    );
    expect(
      error(DateTime(2026, 11, 1), oldEnd: DateTime(2026, 11, 2)),
      isNotNull,
    );
    expect(error(DateTime(2026, 11, 2), oldEnd: DateTime(2026, 11, 1)), isNull);
    expect(
      error(DateTime(2026, 10, 30), oldEnd: DateTime(2026, 10, 1)),
      isNull,
    );
    expect(error(DateTime(2026, 10, 30)), isNull);
  });
}
