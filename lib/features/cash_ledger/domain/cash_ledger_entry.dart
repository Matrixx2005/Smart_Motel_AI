/// Loại dòng trong sổ quỹ — gộp từ 2 bảng khác nhau (`payments` và
/// `expenses`) thành MỘT danh sách dòng tiền duy nhất theo thời gian,
/// để chủ trọ thấy "thực tế tiền ra/vào" mà không phải mở nhiều trang.
enum CashLedgerEntryType {
  invoicePayment('Thu tiền hóa đơn'),
  depositCollected('Thu tiền cọc'),
  depositRefund('Hoàn tiền cọc'),
  expense('Chi phí');

  const CashLedgerEntryType(this.label);

  final String label;
}

/// Một dòng trong sổ quỹ — [amount] có DẤU: dương là tiền THU (vào
/// quỹ), âm là tiền CHI (ra quỹ, gồm cả hoàn cọc và chi phí). Nhờ vậy
/// UI chỉ cần cộng dồn [amount] để ra số dư, không cần `switch` theo
/// [type] mỗi lần tính tổng.
class CashLedgerEntry {
  const CashLedgerEntry({
    required this.id,
    required this.date,
    required this.type,
    required this.description,
    required this.amount,
  });

  final String id;
  final DateTime date;
  final CashLedgerEntryType type;
  final String description;
  final int amount;

  bool get isInflow => amount >= 0;
}
