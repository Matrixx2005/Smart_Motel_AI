import 'contract.dart';

const contractExpiryWarningDays = 30;

DateTime contractCalendarDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);

// Compare calendar dates, even across daylight-saving transitions.
int _calendarDaysBetween(DateTime end, DateTime start) => DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

class ContractExpiry {
  const ContractExpiry(this.daysRemaining);

  final int daysRemaining;
  bool get isOverdue => daysRemaining < 0;
  bool get needsAttention => daysRemaining <= contractExpiryWarningDays;

  String get label {
    if (isOverdue) return 'Quá hạn ${-daysRemaining} ngày';
    if (daysRemaining == 0) return 'Hết hạn hôm nay';
    return 'Còn $daysRemaining ngày';
  }
}

extension ContractExpiryStatus on ContractView {
  ContractExpiry? expiryOn(DateTime today) {
    if (status != ContractStatus.active || endDate == null) return null;
    return ContractExpiry(_calendarDaysBetween(endDate!, today));
  }
}

class ContractValidationException implements Exception {
  const ContractValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}

String? contractEndDateError(DateTime? endDate, DateTime startDate) {
  if (endDate != null && _calendarDaysBetween(endDate, startDate) < 0) {
    return 'Ngày hết hạn phải từ ngày bắt đầu trở đi.';
  }
  return null;
}

String? contractRenewalDateError({
  required DateTime? endDate,
  required DateTime startDate,
  required DateTime today,
  DateTime? currentEndDate,
}) {
  if (endDate == null) return 'Vui lòng chọn ngày hết hạn mới.';
  final startError = contractEndDateError(endDate, startDate);
  if (startError != null) return startError;
  if (_calendarDaysBetween(endDate, today) <= 0) {
    return 'Ngày hết hạn mới phải sau hôm nay.';
  }
  if (currentEndDate != null &&
      _calendarDaysBetween(endDate, currentEndDate) <= 0) {
    return 'Ngày hết hạn mới phải sau hạn hiện tại.';
  }
  return null;
}
