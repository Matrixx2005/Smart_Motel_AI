enum TenantRequestCategory {
  repair('repair', 'Sửa chữa'),
  complaint('complaint', 'Khiếu nại'),
  amenitySuggestion('amenity_suggestion', 'Đề xuất tiện ích'),
  other('other', 'Khác');

  const TenantRequestCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;
  static TenantRequestCategory fromDb(String value) =>
      values.firstWhere((v) => v.dbValue == value, orElse: () => other);
}

enum TenantRequestStatus {
  new_('new', 'Mới'),
  inProgress('in_progress', 'Đang xử lý'),
  resolved('resolved', 'Đã xử lý');

  const TenantRequestStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;
  static TenantRequestStatus fromDb(String value) =>
      values.firstWhere((v) => v.dbValue == value, orElse: () => new_);
}

class TenantRequestEvent {
  const TenantRequestEvent({
    required this.actor,
    required this.status,
    required this.createdAt,
    this.replyChanged = false,
  });
  final String actor;
  final TenantRequestStatus status;
  final DateTime createdAt;
  final bool replyChanged;
  factory TenantRequestEvent.fromJson(Map<String, dynamic> json) =>
      TenantRequestEvent(
        actor: json['actor_name'] as String? ?? 'Quản lý',
        status: TenantRequestStatus.fromDb(json['new_status'] as String),
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
        replyChanged: json['reply_changed'] == true,
      );
}

class TenantRequestFeedback {
  const TenantRequestFeedback({
    required this.rating,
    this.comment,
    required this.submittedAt,
  });

  final int rating;
  final String? comment;
  final DateTime submittedAt;

  factory TenantRequestFeedback.fromJson(Map<String, dynamic> json) =>
      TenantRequestFeedback(
        rating: (json['rating'] as num).toInt(),
        comment: json['comment'] as String?,
        submittedAt: DateTime.parse(json['submitted_at'] as String).toLocal(),
      );
}

class TenantRequest {
  const TenantRequest({
    required this.id,
    required this.contractId,
    required this.roomCode,
    required this.category,
    required this.description,
    required this.status,
    required this.createdAt,
    this.updatedAt,
    this.resolvedAt,
    this.senderName,
    this.landlordNote,
    this.photoPath,
    this.photoPaths = const [],
    this.events = const [],
    this.feedback,
  });
  final String id, contractId, roomCode, description;
  final TenantRequestCategory category;
  final TenantRequestStatus status;
  final String? landlordNote, photoPath, senderName;
  final DateTime createdAt;
  final DateTime? updatedAt, resolvedAt;
  final List<String> photoPaths;
  final List<TenantRequestEvent> events;
  final TenantRequestFeedback? feedback;
  DateTime get version => updatedAt ?? createdAt;
  List<String> get evidencePaths => {
        ...photoPaths,
        if (photoPath != null && photoPath!.isNotEmpty) photoPath!,
      }.toList();
  factory TenantRequest.fromJson(Map<String, dynamic> json) {
    final contract = json['contracts'] as Map<String, dynamic>?;
    final room = contract?['rooms'] as Map<String, dynamic>?;
    return TenantRequest(
      id: json['id'] as String,
      contractId: json['contract_id'] as String,
      roomCode:
          json['room_code'] as String? ?? room?['code'] as String? ?? '(?)',
      category: TenantRequestCategory.fromDb(
        json['category'] as String? ?? 'other',
      ),
      description: json['description'] as String,
      status: TenantRequestStatus.fromDb(json['status'] as String? ?? 'new'),
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      updatedAt: DateTime.tryParse(
        json['updated_at'] as String? ?? '',
      )?.toLocal(),
      resolvedAt: DateTime.tryParse(
        json['resolved_at'] as String? ?? '',
      )?.toLocal(),
      senderName: json['sender_name'] as String?,
      landlordNote: json['landlord_note'] as String?,
      photoPath: json['photo_path'] as String?,
      photoPaths: (json['photo_paths'] as List? ?? const []).cast<String>(),
      events: (json['events'] as List? ?? const [])
          .map(
            (e) => TenantRequestEvent.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      feedback: json['feedback'] is Map
          ? TenantRequestFeedback.fromJson(
              Map<String, dynamic>.from(json['feedback'] as Map),
            )
          : null,
    );
  }
}

class TenantRequestQuery {
  const TenantRequestQuery({
    this.status,
    this.category,
    this.search = '',
    this.page = 0,
  });
  final TenantRequestStatus? status;
  final TenantRequestCategory? category;
  final String search;
  final int page;
  static const pageSize = 20;
}

class TenantRequestPage {
  const TenantRequestPage(this.items, this.total);
  final List<TenantRequest> items;
  final int total;
  factory TenantRequestPage.fromJson(Map<String, dynamic> json) =>
      TenantRequestPage(
        (json['items'] as List? ?? [])
            .map(
              (e) =>
                  TenantRequest.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(),
        (json['total'] as num?)?.toInt() ?? 0,
      );
}

class TenantRequestCounts {
  const TenantRequestCounts({
    this.newCount = 0,
    this.inProgress = 0,
    this.resolved = 0,
  });
  final int newCount, inProgress, resolved;
  int get total => newCount + inProgress + resolved;
  factory TenantRequestCounts.fromJson(Map<String, dynamic> json) =>
      TenantRequestCounts(
        newCount: (json['new'] as num?)?.toInt() ?? 0,
        inProgress: (json['in_progress'] as num?)?.toInt() ?? 0,
        resolved: (json['resolved'] as num?)?.toInt() ?? 0,
      );
}
