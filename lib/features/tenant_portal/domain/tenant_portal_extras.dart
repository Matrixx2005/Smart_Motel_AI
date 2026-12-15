import '../../billing/domain/payment_info.dart';

class PortalOccupant {
  const PortalOccupant(
      {required this.fullName, required this.isRepresentative});
  final String fullName;
  final bool isRepresentative;
  factory PortalOccupant.fromJson(Map<String, dynamic> json) => PortalOccupant(
        fullName: json['full_name'] as String? ?? '',
        isRepresentative: json['is_representative'] == true,
      );
}

class PortalAsset {
  const PortalAsset(
      {required this.name,
      required this.quantity,
      required this.condition,
      this.notes});
  final String name;
  final int quantity;
  final String condition;
  final String? notes;
  factory PortalAsset.fromJson(Map<String, dynamic> json) => PortalAsset(
        name: json['name'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        condition: json['condition'] as String? ?? 'good',
        notes: json['notes'] as String?,
      );
}

/// Nhãn tiếng Việt cho tình trạng tài sản/phòng.
String assetConditionLabel(String value) => switch (value) {
      'new' => 'Mới',
      'good' => 'Tốt',
      'worn' => 'Cũ',
      'damaged' => 'Hư hỏng',
      'missing' => 'Mất',
      _ => value,
    };

class PortalHandoverItem {
  const PortalHandoverItem(
      {required this.assetName, required this.condition, this.note});
  final String assetName;
  final String condition;
  final String? note;
  factory PortalHandoverItem.fromJson(Map<String, dynamic> json) =>
      PortalHandoverItem(
        assetName: json['asset_name'] as String? ?? '',
        condition: json['condition'] as String? ?? 'good',
        note: json['note'] as String?,
      );
}

class PortalHandover {
  const PortalHandover({
    required this.type,
    required this.date,
    required this.items,
    this.notes,
    this.compensationAmount,
  });
  final String type; // check_in | check_out
  final DateTime date;
  final String? notes;
  final int? compensationAmount;
  final List<PortalHandoverItem> items;
  String get typeLabel => type == 'check_out' ? 'Trả phòng' : 'Nhận phòng';
  factory PortalHandover.fromJson(Map<String, dynamic> json) => PortalHandover(
        type: json['type'] as String? ?? 'check_in',
        date: DateTime.parse(json['date'] as String),
        notes: json['notes'] as String?,
        compensationAmount: (json['compensation_amount'] as num?)?.toInt(),
        items: (json['items'] as List? ?? [])
            .map((e) => PortalHandoverItem.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class PortalRenewal {
  const PortalRenewal({
    required this.id,
    required this.months,
    required this.status,
    this.note,
    this.response,
  });
  final String id;
  final int months;
  final String status; // pending | approved | declined | cancelled
  final String? note;
  final String? response;
  bool get isPending => status == 'pending';
  factory PortalRenewal.fromJson(Map<String, dynamic> json) => PortalRenewal(
        id: json['id'] as String,
        months: (json['months'] as num).toInt(),
        status: json['status'] as String,
        note: json['note'] as String?,
        response: json['response'] as String?,
      );
}

/// Dữ liệu bổ sung của cổng người thuê (RPC `tenant_portal_extras`).
class TenantPortalExtras {
  const TenantPortalExtras({
    this.payment,
    this.occupants = const [],
    this.assets = const [],
    this.handover = const [],
    this.contractTemplate,
    this.tenantSignature,
    this.landlordSignature,
    this.renewal,
  });

  final PaymentInfo? payment;
  final List<PortalOccupant> occupants;
  final List<PortalAsset> assets;
  final List<PortalHandover> handover;
  final String? contractTemplate;
  final String? tenantSignature;
  final String? landlordSignature;
  final PortalRenewal? renewal;

  static const empty = TenantPortalExtras();

  factory TenantPortalExtras.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) build) =>
        (json[key] as List? ?? [])
            .map((e) => build(Map<String, dynamic>.from(e as Map)))
            .toList();
    return TenantPortalExtras(
      payment: json['payment'] is Map
          ? PaymentInfo.fromJson(
              Map<String, dynamic>.from(json['payment'] as Map))
          : null,
      occupants: list('occupants', PortalOccupant.fromJson),
      assets: list('assets', PortalAsset.fromJson),
      handover: list('handover', PortalHandover.fromJson),
      contractTemplate: json['contract_template'] as String?,
      tenantSignature: json['tenant_signature'] as String?,
      landlordSignature: json['landlord_signature'] as String?,
      renewal: json['renewal'] is Map
          ? PortalRenewal.fromJson(
              Map<String, dynamic>.from(json['renewal'] as Map))
          : null,
    );
  }
}
