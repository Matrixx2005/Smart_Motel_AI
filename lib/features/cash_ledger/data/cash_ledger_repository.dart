import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/cash_ledger_entry.dart';

/// Thao tác đọc cho "Sổ quỹ" — gộp `payments` (thu tiền hóa đơn, thu/
/// hoàn cọc) và `expenses` (chi phí) của MỘT nhà trọ trong MỘT tháng
/// thành danh sách [CashLedgerEntry] duy nhất, mới nhất trước.
///
/// `payments` chỉ có `contract_id` (không có `property_id` trực
/// tiếp), nên để lọc theo nhà trọ phải đi qua 2 bước: (1) lấy danh
/// sách `contract_id` thuộc nhà trọ qua join `contracts -> rooms`
/// (đúng pattern một-cấp đã dùng ở `BillingRepository`), rồi (2) lọc
/// `payments.contract_id` theo danh sách đó bằng `inFilter` — AN TOÀN
/// hơn so với thử lọc qua embed 2 cấp (`payments -> contracts ->
/// rooms`) vốn chưa có tiền lệ trong codebase này. Phần EMBED để lấy
/// mã phòng hiển thị (không phải để lọc) thì dùng embed lồng bình
/// thường, vì PostgREST luôn hỗ trợ embed nhiều cấp cho mục đích SELECT.
class CashLedgerRepository {
  CashLedgerRepository(this._client);

  final SupabaseClient _client;

  Future<List<String>> _contractIdsForProperty(String propertyId) async {
    final rows = await _client
        .from('contracts')
        .select('id, rooms!inner(property_id)')
        .eq('rooms.property_id', propertyId);
    return (rows as List).map((row) => row['id'] as String).toList();
  }

  Future<List<CashLedgerEntry>> fetchLedger({
    required String propertyId,
    required DateTime periodMonth,
  }) async {
    final start = DateTime(periodMonth.year, periodMonth.month, 1);
    final end = DateTime(periodMonth.year, periodMonth.month + 1, 1);

    final entries = <CashLedgerEntry>[];

    final contractIds = await _contractIdsForProperty(propertyId);
    if (contractIds.isNotEmpty) {
      final paymentRows = await _client
          .from('payments')
          .select(
              'id, kind, amount, paid_at, contracts!inner(rooms!inner(code))')
          .inFilter('contract_id', contractIds)
          .gte('paid_at', start.toUtc().toIso8601String())
          .lt('paid_at', end.toUtc().toIso8601String());

      for (final row in paymentRows as List) {
        final map = row as Map<String, dynamic>;
        final contract = map['contracts'] as Map<String, dynamic>?;
        final room = contract?['rooms'] as Map<String, dynamic>?;
        final roomCode = room?['code'] as String? ?? '(?)';
        final kind = map['kind'] as String? ?? 'other';
        final amount = _asInt(map['amount']);

        final CashLedgerEntryType type;
        final int signedAmount;
        switch (kind) {
          case 'deposit':
            type = CashLedgerEntryType.depositCollected;
            signedAmount = amount;
          case 'deposit_refund':
            type = CashLedgerEntryType.depositRefund;
            signedAmount = -amount;
          case 'invoice':
          default:
            type = CashLedgerEntryType.invoicePayment;
            signedAmount = amount;
        }

        entries.add(CashLedgerEntry(
          id: map['id'] as String,
          date: DateTime.parse(map['paid_at'] as String),
          type: type,
          description: '${type.label} • Phòng $roomCode',
          amount: signedAmount,
        ));
      }
    }

    final expenseRows = await _client
        .from('expenses')
        .select('id, description, amount, expense_date')
        .eq('property_id', propertyId)
        .gte('expense_date', _dateOnly(start))
        .lt('expense_date', _dateOnly(end));

    for (final row in expenseRows as List) {
      final map = row as Map<String, dynamic>;
      entries.add(CashLedgerEntry(
        id: map['id'] as String,
        date: DateTime.parse(map['expense_date'] as String),
        type: CashLedgerEntryType.expense,
        description: map['description'] as String,
        amount: -_asInt(map['amount']),
      ));
    }

    entries.sort((a, b) => b.date.compareTo(a.date));
    return entries;
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
