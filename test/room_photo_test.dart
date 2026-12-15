import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room_photo.dart';

void main() {
  test('Room.fromJson parses amenities array, defaults to empty', () {
    final withAmenities = Room.fromJson({
      'id': 'r1',
      'property_id': 'p1',
      'code': 'P101',
      'base_rent': 1000000,
      'status': 'available',
      'created_at': '2026-01-01T00:00:00Z',
      'amenities': ['Wifi', 'Điều hòa'],
    });
    expect(withAmenities.amenities, ['Wifi', 'Điều hòa']);

    final withoutAmenities = Room.fromJson({
      'id': 'r1',
      'property_id': 'p1',
      'code': 'P101',
      'base_rent': 1000000,
      'status': 'available',
      'created_at': '2026-01-01T00:00:00Z',
    });
    expect(withoutAmenities.amenities, isEmpty);
  });

  test('commonRoomAmenities has no duplicates', () {
    expect(commonRoomAmenities.toSet().length, commonRoomAmenities.length);
  });

  test('RoomPhoto.fromJson parses sort_order as int regardless of wire type',
      () {
    final photo = RoomPhoto.fromJson({
      'id': 'ph1',
      'room_id': 'r1',
      'storage_path': 'r1/123.jpg',
      'sort_order': '2',
      'created_at': '2026-01-01T00:00:00Z',
    });
    expect(photo.sortOrder, 2);
    expect(photo.signedUrl, isNull);
  });

  test('copyWith only overrides signedUrl, keeps other fields', () {
    final photo = RoomPhoto(
      id: 'ph1',
      roomId: 'r1',
      storagePath: 'r1/123.jpg',
      sortOrder: 0,
      createdAt: DateTime(2026, 1, 1),
    );
    final withUrl = photo.copyWith(signedUrl: 'https://example.com/signed');
    expect(withUrl.signedUrl, 'https://example.com/signed');
    expect(withUrl.id, photo.id);
    expect(withUrl.storagePath, photo.storagePath);
  });
}
