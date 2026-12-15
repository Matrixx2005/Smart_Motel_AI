import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/maintenance_task.dart';

/// Lỗi nghiệp vụ khi thao tác việc bảo trì — hiển thị trực tiếp cho
/// người dùng (khác với lỗi Postgrest thô, xem `db_error_translator.dart`).
class MaintenanceValidationException implements Exception {
  const MaintenanceValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `maintenance_tasks` — xem
/// `database/maintenance.sql` để biết cấu trúc bảng và RLS (chỉ
/// owner/manager được thêm/sửa/xóa, mọi thành viên nhà trọ xem được).
class MaintenanceRepository {
  MaintenanceRepository(this._client);

  final SupabaseClient _client;

  /// Toàn bộ việc bảo trì của nhà trọ, hạn gần nhất trước — dùng cho
  /// trang Bảo trì. Join thêm `rooms(code)` để hiển thị mã phòng mà
  /// không cần truy vấn riêng.
  Future<List<MaintenanceTask>> fetchTasks(String propertyId) async {
    final rows = await _client
        .from('maintenance_tasks')
        .select('*, rooms(code)')
        .eq('property_id', propertyId)
        .order('next_due_date', ascending: true);

    return (rows as List)
        .map((row) => MaintenanceTask.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<MaintenanceTask> createTask({
    required String propertyId,
    required String title,
    required DateTime nextDueDate,
    String? roomId,
    String? notes,
    int? recurrenceDays,
  }) async {
    _validate(title: title, recurrenceDays: recurrenceDays);
    final row = await _client
        .from('maintenance_tasks')
        .insert({
          'property_id': propertyId,
          'room_id': roomId,
          'title': title.trim(),
          'notes':
              (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
          'recurrence_days': recurrenceDays,
          'next_due_date': _dateOnly(nextDueDate),
          'created_by': _client.auth.currentUser?.id,
        })
        .select('*, rooms(code)')
        .single();
    return MaintenanceTask.fromJson(row);
  }

  Future<MaintenanceTask> updateTask({
    required String taskId,
    required String title,
    required DateTime nextDueDate,
    String? roomId,
    String? notes,
    int? recurrenceDays,
  }) async {
    _validate(title: title, recurrenceDays: recurrenceDays);
    final row = await _client
        .from('maintenance_tasks')
        .update({
          'room_id': roomId,
          'title': title.trim(),
          'notes':
              (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
          'recurrence_days': recurrenceDays,
          'next_due_date': _dateOnly(nextDueDate),
        })
        .eq('id', taskId)
        .select('*, rooms(code)')
        .single();
    return MaintenanceTask.fromJson(row);
  }

  Future<void> deleteTask(String taskId) async {
    await _client.from('maintenance_tasks').delete().eq('id', taskId);
  }

  /// Đánh dấu hoàn thành (hoặc bỏ qua). Nếu việc có lặp lại
  /// (`recurrence_days` khác null) và đánh dấu "hoàn thành", tự tạo
  /// NGAY một task mới cùng nội dung với hạn kế tiếp = hôm nay +
  /// `recurrence_days`, để lần sau vẫn thấy nhắc nhở mà không mất lịch
  /// sử của task vừa hoàn thành (khác với việc chỉ lùi
  /// `next_due_date` trên task cũ, vốn sẽ xóa luôn ngày-hoàn-thành cũ).
  Future<void> markTaskStatus({
    required MaintenanceTask task,
    required MaintenanceStatus status,
  }) async {
    final now = DateTime.now();
    await _client.from('maintenance_tasks').update({
      'status': status.dbValue,
      'last_completed_at':
          status == MaintenanceStatus.completed ? now.toIso8601String() : null,
    }).eq('id', task.id);

    if (status == MaintenanceStatus.completed && task.recurrenceDays != null) {
      await _client.from('maintenance_tasks').insert({
        'property_id': task.propertyId,
        'room_id': task.roomId,
        'title': task.title,
        'notes': task.notes,
        'recurrence_days': task.recurrenceDays,
        'next_due_date':
            _dateOnly(now.add(Duration(days: task.recurrenceDays!))),
        'created_by': _client.auth.currentUser?.id,
      });
    }
  }

  void _validate({required String title, int? recurrenceDays}) {
    if (title.trim().isEmpty) {
      throw const MaintenanceValidationException(
          'Tên việc bảo trì không được để trống.');
    }
    if (recurrenceDays != null && recurrenceDays <= 0) {
      throw const MaintenanceValidationException(
          'Chu kỳ lặp lại phải lớn hơn 0 ngày.');
    }
  }

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
