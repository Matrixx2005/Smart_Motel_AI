/// Trạng thái một việc bảo trì (cột `status`, enum Postgres
/// `maintenance_status` — xem `database/maintenance.sql`).
enum MaintenanceStatus {
  pending('pending', 'Chưa làm'),
  completed('completed', 'Đã hoàn thành'),
  skipped('skipped', 'Đã bỏ qua');

  const MaintenanceStatus(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static MaintenanceStatus fromDb(String value) {
    return MaintenanceStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => MaintenanceStatus.pending,
    );
  }
}

/// Một việc bảo trì/kiểm tra định kỳ (bảng `maintenance_tasks`) — ví
/// dụ "Bảo trì máy lạnh phòng 101" (gắn 1 phòng cụ thể, [roomId] khác
/// null) hoặc "Kiểm tra PCCC toàn nhà" (áp dụng cả nhà trọ, [roomId]
/// null — xem [roomCode] cũng null trong trường hợp này).
///
/// [recurrenceDays] khác null nghĩa là việc LẶP LẠI: sau khi đánh dấu
/// hoàn thành, một task mới tự được tạo với [nextDueDate] = ngày hoàn
/// thành + [recurrenceDays] (xem `MaintenanceRepository.completeTask`).
class MaintenanceTask {
  const MaintenanceTask({
    required this.id,
    required this.propertyId,
    required this.title,
    required this.nextDueDate,
    required this.status,
    this.roomId,
    this.roomCode,
    this.notes,
    this.recurrenceDays,
    this.lastCompletedAt,
  });

  final String id;
  final String propertyId;
  final String? roomId;

  /// Mã phòng để hiển thị — lấy từ join với `rooms` (xem
  /// `MaintenanceRepository.fetchTasks`), không phải cột thật trên
  /// `maintenance_tasks`. `null` nếu task áp dụng cho cả nhà trọ.
  final String? roomCode;

  final String title;
  final String? notes;
  final int? recurrenceDays;
  final DateTime nextDueDate;
  final MaintenanceStatus status;
  final DateTime? lastCompletedAt;

  bool get isRecurring => recurrenceDays != null;

  /// Quá hạn nếu còn `pending` và hạn đã qua (so theo ngày, không theo giờ).
  bool isOverdue(DateTime today) {
    if (status != MaintenanceStatus.pending) return false;
    final d = DateTime(today.year, today.month, today.day);
    return nextDueDate.isBefore(d);
  }

  /// Sắp đến hạn trong vòng [withinDays] ngày tới (mặc định dùng ở UI: 7).
  bool isDueSoon(DateTime today, {int withinDays = 7}) {
    if (status != MaintenanceStatus.pending) return false;
    final d = DateTime(today.year, today.month, today.day);
    final diff = nextDueDate.difference(d).inDays;
    return diff >= 0 && diff <= withinDays;
  }

  factory MaintenanceTask.fromJson(Map<String, dynamic> json) {
    return MaintenanceTask(
      id: json['id'] as String,
      propertyId: json['property_id'] as String,
      roomId: json['room_id'] as String?,
      // Khi select không join `rooms`, key này không tồn tại — `as String?`
      // trả null an toàn trong cả hai trường hợp.
      roomCode: (json['rooms'] as Map<String, dynamic>?)?['code'] as String?,
      title: json['title'] as String,
      notes: json['notes'] as String?,
      recurrenceDays: json['recurrence_days'] as int?,
      nextDueDate: DateTime.parse(json['next_due_date'] as String),
      status: MaintenanceStatus.fromDb(json['status'] as String),
      lastCompletedAt: json['last_completed_at'] == null
          ? null
          : DateTime.parse(json['last_completed_at'] as String),
    );
  }
}
