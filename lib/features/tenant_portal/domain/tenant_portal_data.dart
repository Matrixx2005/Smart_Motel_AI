import '../../billing/domain/invoice.dart';
import '../../billing/domain/meter_type.dart';
import '../../payments/domain/payment.dart';
import '../../services/domain/property_service.dart';
import '../../tenants/domain/contract.dart';

/// Một dòng chi tiết hóa đơn trong kết quả tra cứu công khai — cấu
/// trúc giống `InvoiceItem` (billing/domain/invoice.dart) nhưng tách
/// riêng model để `tenant_portal` không phụ thuộc vào cột `id` (RPC
/// `tenant_portal_lookup` không trả về `id` của từng dòng, chỉ trả
/// đủ để hiển thị).
class TenantPortalInvoiceItem {
  const TenantPortalInvoiceItem({
    required this.itemType,
    required this.description,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
  });

  final InvoiceItemType itemType;
  final String description;
  final double quantity;
  final int unitPrice;
  final int amount;

  factory TenantPortalInvoiceItem.fromJson(Map<String, dynamic> json) {
    return TenantPortalInvoiceItem(
      itemType: InvoiceItemType.fromDb(json['item_type'] as String),
      description: json['description'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      unitPrice: _asInt(json['unit_price']),
      amount: _asInt(json['amount']),
    );
  }
}

/// Một hóa đơn trong kết quả tra cứu — khớp phần `invoices` do RPC
/// `tenant_portal_lookup` (`database/tenant_portal_lookup.sql`) trả
/// về, KHÔNG gồm ảnh/room_id (không cần cho trang tra cứu).
class TenantPortalInvoice {
  const TenantPortalInvoice({
    required this.id,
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
  final DateTime periodMonth;
  final DateTime? issueDate;
  final DateTime? dueDate;
  final int subtotal;
  final int previousBalance;
  final int total;
  final int paidAmount;
  final InvoiceStatus status;
  final List<TenantPortalInvoiceItem> items;

  int get remaining => total - paidAmount;

  factory TenantPortalInvoice.fromJson(Map<String, dynamic> json) {
    final itemRows = (json['items'] as List<dynamic>? ?? [])
        .map((row) =>
            TenantPortalInvoiceItem.fromJson(row as Map<String, dynamic>))
        .toList();
    return TenantPortalInvoice(
      id: json['id'] as String,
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
}

/// Một người trong hợp đồng — rút gọn từ `ContractTenantInfo` (chỉ
/// cần tên + vai trò đại diện, không cần `tenantId`/`phone` cho
/// người xem ngoài hệ thống).
class TenantPortalTenant {
  const TenantPortalTenant(
      {required this.fullName, required this.isRepresentative});

  final String fullName;
  final bool isRepresentative;

  factory TenantPortalTenant.fromJson(Map<String, dynamic> json) {
    return TenantPortalTenant(
      fullName: json['full_name'] as String? ?? '(không rõ)',
      isRepresentative: json['is_representative'] as bool? ?? false,
    );
  }
}

/// Thông tin tóm tắt hợp đồng trong kết quả tra cứu.
///
/// [monthlyRent]/[depositAmount]/[depositStatus] là `null` khi chủ
/// trọ đã TẮT "Hiện hóa đơn & tiền điện nước" (xem
/// [TenantPortalSettings.showBilling]) — RPC `tenant_portal_lookup`
/// không trả số liệu này ra ngoài trong trường hợp đó (ẩn ở tầng SQL,
/// không phải ẩn ở UI), nên model phải cho phép null thay vì giả định
/// luôn có giá trị.
class TenantPortalContract {
  const TenantPortalContract({
    required this.id,
    required this.roomCode,
    required this.startDate,
    this.endDate,
    this.monthlyRent,
    this.depositAmount,
    this.depositStatus,
    required this.status,
  });

  final String id;
  final String roomCode;
  final DateTime startDate;
  final DateTime? endDate;
  final int? monthlyRent;
  final int? depositAmount;
  final DepositStatus? depositStatus;
  final ContractStatus status;

  factory TenantPortalContract.fromJson(Map<String, dynamic> json) {
    return TenantPortalContract(
      id: json['id'] as String,
      roomCode: json['room_code'] as String,
      startDate: DateTime.parse(json['start_date'] as String),
      endDate: json['end_date'] != null
          ? DateTime.parse(json['end_date'] as String)
          : null,
      monthlyRent: _asIntOrNull(json['monthly_rent']),
      depositAmount: _asIntOrNull(json['deposit_amount']),
      depositStatus: json['deposit_status'] == null
          ? null
          : DepositStatus.fromDb(json['deposit_status'] as String),
      status: ContractStatus.fromDb(json['status'] as String),
    );
  }
}

/// Cài đặt cổng người thuê của nhà trọ (chủ trọ chọn ở trang "Nhà
/// trọ" → cài đặt cổng người thuê, lưu ở `properties.tenant_portal_*`)
/// — RPC `tenant_portal_lookup` trả kèm để trang tra cứu biết PHẦN
/// NÀO được hiện/làm, không cần đoán từ việc dữ liệu có mặt hay không.
class TenantPortalSettings {
  const TenantPortalSettings(
      {required this.showBilling, required this.allowRequests});

  final bool showBilling;
  final bool allowRequests;

  factory TenantPortalSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const TenantPortalSettings(showBilling: true, allowRequests: true);
    }
    return TenantPortalSettings(
      showBilling: json['show_billing'] as bool? ?? true,
      allowRequests: json['allow_requests'] as bool? ?? true,
    );
  }
}

/// Một yêu cầu/phản hồi đã gửi trước đó (tối đa 3 gần nhất, do RPC
/// `tenant_portal_lookup` trả về) — để người thuê biết yêu cầu cũ đang
/// ở trạng thái nào mà không cần hỏi lại chủ trọ.
class TenantPortalRequestSummary {
  const TenantPortalRequestSummary({
    required this.category,
    required this.description,
    required this.status,
    required this.createdAt,
    this.landlordNote,
  });

  final String category;
  final String description;
  final String status;
  final String? landlordNote;
  final DateTime createdAt;

  factory TenantPortalRequestSummary.fromJson(Map<String, dynamic> json) {
    return TenantPortalRequestSummary(
      category: json['category'] as String? ?? 'other',
      description: json['description'] as String? ?? '',
      status: json['status'] as String? ?? 'new',
      landlordNote: json['landlord_note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

/// Thông tin nhà trọ — LUÔN hiện ở cổng tra cứu (tên/địa chỉ không
/// phải số liệu tài chính; [contactPhone] cũng vậy, xem
/// `Property.tenantPortalContactPhone`).
class TenantPortalPropertyInfo {
  const TenantPortalPropertyInfo(
      {required this.name, this.address, this.contactPhone});

  final String name;
  final String? address;
  final String? contactPhone;

  factory TenantPortalPropertyInfo.fromJson(Map<String, dynamic> json) {
    return TenantPortalPropertyInfo(
      name: json['name'] as String? ?? '',
      address: json['address'] as String?,
      contactPhone: json['contact_phone'] as String?,
    );
  }
}

/// Một lần thu tiền thực tế (bảng `payments`) trong lịch sử thanh
/// toán của hợp đồng — khác hóa đơn ([TenantPortalInvoice], là khoản
/// PHẢI trả), đây là khoản ĐÃ trả, tối đa 12 lần gần nhất. `null` khi
/// chủ trọ tắt "Hiện hóa đơn & tiền điện nước" (ẩn ở tầng SQL).
class TenantPortalPayment {
  const TenantPortalPayment({
    required this.kind,
    required this.amount,
    required this.method,
    required this.paidAt,
  });

  final PaymentKind kind;
  final int amount;
  final PaymentMethod method;
  final DateTime paidAt;

  factory TenantPortalPayment.fromJson(Map<String, dynamic> json) {
    return TenantPortalPayment(
      kind: PaymentKind.fromDb(json['kind'] as String? ?? 'other'),
      amount: _asInt(json['amount']),
      method: PaymentMethod.fromDb(json['method'] as String? ?? 'cash'),
      paidAt: DateTime.parse(json['paid_at'] as String),
    );
  }
}

/// Một kỳ chỉ số điện/nước đã ghi của phòng — tối đa 12 kỳ gần nhất
/// mỗi loại đồng hồ. [previousValue]/[consumption] là `null` khi
/// chưa có kỳ trước để so sánh (lần ghi đầu tiên) hoặc khi ẩn hóa
/// đơn; toàn bộ danh sách này rỗng khi chủ trọ tắt hiện hóa đơn.
class TenantPortalMeterReading {
  const TenantPortalMeterReading({
    required this.meterType,
    required this.periodMonth,
    required this.readingValue,
    this.previousValue,
    this.consumption,
  });

  final MeterType meterType;
  final DateTime periodMonth;
  final double readingValue;
  final double? previousValue;
  final double? consumption;

  factory TenantPortalMeterReading.fromJson(Map<String, dynamic> json) {
    return TenantPortalMeterReading(
      meterType:
          MeterType.fromDb(json['meter_type'] as String? ?? 'electricity'),
      periodMonth: DateTime.parse(json['period_month'] as String),
      readingValue: _asDouble(json['reading_value']),
      previousValue: _asDoubleOrNull(json['previous_value']),
      consumption: _asDoubleOrNull(json['consumption']),
    );
  }
}

/// Một dịch vụ đang gán cho hợp đồng. [name]/[billingType]/[quantity]
/// luôn hiện (giống tiện nghi phòng, không phải số liệu nhạy cảm);
/// [unitPrice]/[amount] chỉ có khi chủ trọ cho hiện hóa đơn.
class TenantPortalService {
  const TenantPortalService({
    required this.name,
    required this.billingType,
    required this.quantity,
    this.unitPrice,
    this.amount,
    required this.isActive,
  });

  final String name;
  final ServiceBillingType billingType;
  final double quantity;
  final int? unitPrice;
  final int? amount;
  final bool isActive;

  factory TenantPortalService.fromJson(Map<String, dynamic> json) {
    return TenantPortalService(
      name: json['name'] as String? ?? '',
      billingType: ServiceBillingType.fromDb(
          json['billing_type'] as String? ?? 'per_room'),
      quantity: _asDouble(json['quantity']),
      unitPrice: _asIntOrNull(json['unit_price']),
      amount: _asIntOrNull(json['amount']),
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

/// Toàn bộ kết quả trả về cho một lượt tra cứu thành công — gộp
/// trực tiếp từ `jsonb` mà hàm `tenant_portal_lookup` trả về.
class TenantPortalResult {
  const TenantPortalResult({
    required this.property,
    required this.contract,
    required this.tenants,
    required this.invoices,
    required this.payments,
    required this.meterReadings,
    required this.services,
    required this.settings,
    required this.requests,
    this.meterHistoryLimited = false,
  });

  final TenantPortalPropertyInfo property;
  final TenantPortalContract contract;
  final List<TenantPortalTenant> tenants;
  final List<TenantPortalInvoice> invoices;
  final List<TenantPortalPayment> payments;
  final List<TenantPortalMeterReading> meterReadings;
  final List<TenantPortalService> services;
  final TenantPortalSettings settings;
  final List<TenantPortalRequestSummary> requests;
  final bool meterHistoryLimited;

  factory TenantPortalResult.fromJson(Map<String, dynamic> json) {
    return TenantPortalResult(
      property: TenantPortalPropertyInfo.fromJson(
        json['property'] as Map<String, dynamic>? ?? const {},
      ),
      contract: TenantPortalContract.fromJson(
          json['contract'] as Map<String, dynamic>),
      tenants: (json['tenants'] as List<dynamic>? ?? [])
          .map(
              (row) => TenantPortalTenant.fromJson(row as Map<String, dynamic>))
          .toList(),
      invoices: (json['invoices'] as List<dynamic>? ?? [])
          .map((row) =>
              TenantPortalInvoice.fromJson(row as Map<String, dynamic>))
          .toList(),
      payments: (json['payments'] as List<dynamic>? ?? [])
          .map((row) =>
              TenantPortalPayment.fromJson(row as Map<String, dynamic>))
          .toList(),
      meterReadings: (json['meter_readings'] as List<dynamic>? ?? [])
          .map((row) =>
              TenantPortalMeterReading.fromJson(row as Map<String, dynamic>))
          .toList(),
      services: (json['services'] as List<dynamic>? ?? [])
          .map((row) =>
              TenantPortalService.fromJson(row as Map<String, dynamic>))
          .toList(),
      settings: TenantPortalSettings.fromJson(
          json['settings'] as Map<String, dynamic>?),
      requests: (json['requests'] as List<dynamic>? ?? [])
          .map((row) =>
              TenantPortalRequestSummary.fromJson(row as Map<String, dynamic>))
          .toList(),
      meterHistoryLimited: json['meter_history_limited'] == true,
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.parse(value);
  return 0;
}

int? _asIntOrNull(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}

double? _asDoubleOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
