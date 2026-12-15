import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/room.dart';
import '../domain/room_photo.dart';
import 'picked_image.dart';
import 'room_image_validation.dart';

const _photosBucket = 'room-photos';

/// Thời hạn URL ký để xem ảnh — bucket `room-photos` là bucket RIÊNG
/// TƯ (không public), nên mỗi lần hiển thị phải tạo URL có hạn thay vì
/// dùng URL cố định. 1 giờ là đủ cho một phiên xem/quản lý ảnh.
const _signedUrlExpirySeconds = 3600;

/// Thao tác dữ liệu cho bảng `rooms` + ảnh phòng (`room_photos` +
/// Storage bucket `room-photos`). Xem
/// `database/room_photos_and_amenities.sql` để biết cấu trúc bảng,
/// quy ước đường dẫn file, và RLS.
class RoomRepository {
  RoomRepository(this._client);

  final SupabaseClient _client;

  Future<List<Room>> fetchRooms(String propertyId) async {
    final rooms = <Room>[];
    for (var offset = 0;;) {
      final rows = await _client
          .from('rooms')
          .select()
          .eq('property_id', propertyId)
          .filter('deleted_at', 'is', null)
          .order('floor', ascending: true)
          .order('code', ascending: true)
          .order('id')
          .range(offset, offset + 299);
      if (rows.isEmpty) break;
      rooms.addAll(rows.map(Room.fromJson));
      offset += rows.length;
    }
    return rooms;
  }

  Future<Room> createRoom({
    required String propertyId,
    required String code,
    required int baseRent,
    int? floor,
    double? areaM2,
    String? notes,
    List<String> amenities = const [],
  }) async {
    final row = await _client
        .from('rooms')
        .insert({
          'property_id': propertyId,
          'code': code,
          'floor': floor,
          'area_m2': areaM2,
          'base_rent': baseRent,
          'notes': notes,
          'amenities': amenities,
        })
        .select()
        .single();

    return Room.fromJson(row);
  }

  /// Tạo nhiều phòng cùng lúc theo mẫu "tiền tố + số thứ tự", ví dụ
  /// prefix "P1" + từ 1 đến 6 -> P11, P12, ..., P16.
  Future<List<Room>> createRoomsBulk({
    required String propertyId,
    required String codePrefix,
    required int fromNumber,
    required int toNumber,
    required int baseRent,
    int? floor,
  }) async {
    final payload = [
      for (var n = fromNumber; n <= toNumber; n++)
        {
          'property_id': propertyId,
          'code': '$codePrefix$n',
          'floor': floor,
          'base_rent': baseRent,
        },
    ];

    final rows = await _client.from('rooms').insert(payload).select();

    return (rows as List)
        .map((row) => Room.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<Room> updateRoom({
    required String roomId,
    required String code,
    required int baseRent,
    required RoomStatus status,
    int? floor,
    double? areaM2,
    String? notes,
    List<String> amenities = const [],
  }) async {
    final row = await _client
        .from('rooms')
        .update({
          'code': code,
          'floor': floor,
          'area_m2': areaM2,
          'base_rent': baseRent,
          'status': status.dbValue,
          'notes': notes,
          'amenities': amenities,
        })
        .eq('id', roomId)
        .select()
        .single();

    return Room.fromJson(row);
  }

  Future<void> deleteRoom(String roomId) async {
    await _client.from('rooms').delete().eq('id', roomId);
  }

  // -------------------------------------------------------------
  // Ảnh phòng
  // -------------------------------------------------------------

  /// Toàn bộ ảnh của một phòng, kèm URL ký (có hạn) để hiển thị ngay —
  /// ảnh đầu tiên (sort_order nhỏ nhất) là "ảnh đại diện" hiển thị ở
  /// danh sách phòng.
  Future<List<RoomPhoto>> fetchPhotos(String roomId) async {
    final photos = await _fetchPhotoRows(roomId);
    final signed = <RoomPhoto>[];
    for (final photo in photos) {
      final url = await _client.storage
          .from(_photosBucket)
          .createSignedUrl(photo.storagePath, _signedUrlExpirySeconds);
      signed.add(photo.copyWith(signedUrl: url));
    }
    return signed;
  }

  Future<List<RoomPhoto>> _fetchPhotoRows(String roomId) async {
    final rows = await _client
        .from('room_photos')
        .select()
        .eq('room_id', roomId)
        .order('sort_order', ascending: true)
        .order('id');

    return (rows as List)
        .map((row) => RoomPhoto.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  /// Upload một ảnh đã chọn ([PickedImage]) lên Storage rồi ghi
  /// metadata vào `room_photos`. Ảnh mới luôn xếp cuối danh sách hiện
  /// có (sort_order = số ảnh hiện tại) — dùng [setCoverPhoto] nếu muốn
  /// đặt làm ảnh đại diện.
  Future<void> uploadPhoto({
    required String roomId,
    required PickedImage image,
  }) async {
    final ext = validateRoomImage(image);
    final unique =
        '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 32)}';
    final path = '$roomId/$unique.$ext';

    await _client.storage.from(_photosBucket).uploadBinary(
          path,
          image.bytes,
          fileOptions: FileOptions(contentType: image.mimeType),
        );

    try {
      await _client.rpc('management_register_photo',
          params: {'p_room_id': roomId, 'p_path': path});
    } on PostgrestException catch (error) {
      // A confirmed SQL failure rolled back metadata: remove the uploaded orphan.
      // On an ambiguous network failure, keep the file: the server may have committed.
      if (error.code != null && !error.code!.startsWith('08')) {
        try {
          await _client.storage.from(_photosBucket).remove([path]);
        } catch (_) {/* retry/backup cleanup can recover the orphan */}
      }
      rethrow;
    }
  }

  /// Xóa một ảnh — xóa cả file trong Storage lẫn dòng metadata. Xóa
  /// file trước: nếu dòng metadata xóa trước mà xóa file lỗi, ảnh mồ
  /// côi trong Storage còn dễ dọn hơn là metadata trỏ tới file đã mất.
  Future<void> deletePhoto(RoomPhoto photo) async {
    await _client.storage.from(_photosBucket).remove([photo.storagePath]);
    await _client.from('room_photos').delete().eq('id', photo.id);
  }

  /// Atomically promote an authorized photo, serialized per room on the server.
  Future<void> setCoverPhoto({
    required String roomId,
    required RoomPhoto photo,
  }) async {
    await _client.rpc('management_set_cover',
        params: {'p_room_id': roomId, 'p_photo_id': photo.id});
  }
}
