import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/room_asset.dart';

/// Lỗi nghiệp vụ khi thao tác tài sản phòng — hiển thị trực tiếp cho
/// người dùng (khác với lỗi Postgrest thô, xem `db_error_translator.dart`).
class RoomAssetValidationException implements Exception {
  const RoomAssetValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Thao tác dữ liệu cho bảng `room_assets` — xem
/// `database/room_assets.sql` để biết cấu trúc bảng và RLS (chỉ
/// owner/manager của nhà trọ chứa phòng được thêm/sửa/xóa, mọi thành
/// viên xem được).
class RoomAssetRepository {
  RoomAssetRepository(this._client);

  final SupabaseClient _client;

  Future<List<RoomAsset>> fetchAssets(String roomId) async {
    final rows = await _client
        .from('room_assets')
        .select()
        .eq('room_id', roomId)
        .order('created_at', ascending: true);

    return (rows as List)
        .map((row) => RoomAsset.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<RoomAsset> createAsset({
    required String roomId,
    required String name,
    required int quantity,
    required RoomAssetCondition condition,
    int? estimatedValue,
    String? notes,
  }) async {
    _validate(name: name, quantity: quantity, estimatedValue: estimatedValue);
    final row = await _client
        .from('room_assets')
        .insert({
          'room_id': roomId,
          'name': name.trim(),
          'quantity': quantity,
          'estimated_value': estimatedValue,
          'condition': condition.dbValue,
          'notes':
              (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
          'created_by': _client.auth.currentUser?.id,
        })
        .select()
        .single();
    return RoomAsset.fromJson(row);
  }

  Future<RoomAsset> updateAsset({
    required String assetId,
    required String name,
    required int quantity,
    required RoomAssetCondition condition,
    int? estimatedValue,
    String? notes,
  }) async {
    _validate(name: name, quantity: quantity, estimatedValue: estimatedValue);
    final row = await _client
        .from('room_assets')
        .update({
          'name': name.trim(),
          'quantity': quantity,
          'estimated_value': estimatedValue,
          'condition': condition.dbValue,
          'notes':
              (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
        })
        .eq('id', assetId)
        .select()
        .single();
    return RoomAsset.fromJson(row);
  }

  Future<void> deleteAsset(String assetId) async {
    await _client.from('room_assets').delete().eq('id', assetId);
  }

  void _validate(
      {required String name, required int quantity, int? estimatedValue}) {
    if (name.trim().isEmpty) {
      throw const RoomAssetValidationException(
          'Tên tài sản không được để trống.');
    }
    if (quantity <= 0) {
      throw const RoomAssetValidationException('Số lượng phải lớn hơn 0.');
    }
    if (estimatedValue != null && estimatedValue < 0) {
      throw const RoomAssetValidationException(
          'Giá trị ước tính không được âm.');
    }
  }
}
