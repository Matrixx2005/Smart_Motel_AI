/// Loại dòng trong hóa đơn — khớp với enum `invoice_item_type`.
enum InvoiceItemType {
  rent('rent', 'Tiền thuê phòng'),
  electricity('electricity', 'Tiền điện'),
  water('water', 'Tiền nước'),
  service('service', 'Dịch vụ khác'),
  lateFee('late_fee', 'Phí trễ hạn'),
  other('other', 'Khác');

  const InvoiceItemType(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static InvoiceItemType fromDb(String value) {
    return InvoiceItemType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => InvoiceItemType.other,
    );
  }
}

/// Trạng thái hóa đơn — khớp với enum `invoice_status`.
enum InvoiceStatus {
  draft('draft', 'Nháp'),
  issued('issued', 'Đã phát hành'),
  partiallyPaid('partially_paid', 'Đã trả một phần'),
  paid('paid', 'Đã thanh toán'),
  overdue('overdue', 'Quá hạn'),
  void_('void', 'Đã hủy');

  const InvoiceStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static InvoiceStatus fromDb(String value) {
    return InvoiceStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => InvoiceStatus.draft,
    );
  }
}

/// Một dòng chi tiết trong hóa đơn (bảng `invoice_items`). `amount`
/// được Postgres TỰ TÍNH (`amount = round(quantity * unit_price)`) qua
/// trigger `trg_invoice_items_amount` — app chỉ cần truyền
/// `quantity`/`unit_price` khi tạo, không cần tự tính `amount`.
class InvoiceItem {
  const InvoiceItem({
    required this.id,
    required this.itemType,
    required this.description,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
  });

  final String id;
  final InvoiceItemType itemType;
  final String description;
  final double quantity;
  final int unitPrice;
  final int amount;

  factory InvoiceItem.fromJson(Map<String, dynamic> json) {
    return InvoiceItem(
      id: json['id'] as String,
      itemType: InvoiceItemType.fromDb(json['item_type'] as String),
      description: json['description'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      unitPrice: _asInt(json['unit_price']),
      amount: _asInt(json['amount']),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}

/// Model đọc cho một hóa đơn, gộp sẵn mã phòng + danh sách dòng chi
/// tiết (`invoice_items`) để hiển thị trực tiếp lên UI.
class InvoiceView {
  const InvoiceView({
    required this.id,
    required this.contractId,
    required this.roomId,
    required this.roomCode,
    required this.periodMonth,
    this.issueDate,
    this.dueDate,
    required this.subtotal,
    required this.previousBalance,
    required this.total,
    required this.paidAmount,
    required this.status,
    required this.items,
  });

  final String id;
  final String contractId;
  final String roomId;
  final String roomCode;
  final DateTime periodMonth;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final int subtotal;
  final int previousBalance;

  /// Chỉ gồm tiền kỳ này; nợ cũ được thu trên hóa đơn gốc.
  final int total;
  final int paidAmount;
  final InvoiceStatus status;
  final List<InvoiceItem> items;

  int get remaining => total - paidAmount;

  factory InvoiceView.fromJson(Map<String, dynamic> json) {
    final room = json['rooms'] as Map<String, dynamic>?;
    final itemRows = (json['invoice_items'] as List<dynamic>? ?? [])
        .map((row) => InvoiceItem.fromJson(row as Map<String, dynamic>))
        .toList();

    return InvoiceView(
      id: json['id'] as String,
      contractId: json['contract_id'] as String,
      roomId: json['room_id'] as String,
      roomCode: room?['code'] as String? ?? '(?)',
      periodMonth: DateTime.parse(json['period_month'] as String),
      issueDate: json['issue_date'] != null
          ? DateTime.parse(json['issue_date'] as String)
          : null,
      dueDate: json['due_date'] != null
          ? DateTime.parse(json['due_date'] as String)
          : null,
      subtotal: _asInt(json['subtotal']),
      previousBalance: _asInt(json['previous_balance']),
      total: _asInt(json['total']),
      paidAmount: _asInt(json['paid_amount']),
      status: InvoiceStatus.fromDb(json['status'] as String),
      items: itemRows,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.parse(value);
    return 0;
  }
}
