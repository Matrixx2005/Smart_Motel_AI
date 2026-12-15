import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room_filter.dart';

Room room({
  required String code,
  int? floor,
  String? notes,
  RoomStatus status = RoomStatus.available,
  List<String> amenities = const [],
}) =>
    Room(
      id: code,
      propertyId: 'p',
      code: code,
      baseRent: 1000000,
      status: status,
      createdAt: DateTime(2026),
      floor: floor,
      notes: notes,
      amenities: amenities,
    );

void main() {
  final rooms = [
    room(
        code: 'P101',
        floor: 1,
        status: RoomStatus.available,
        amenities: const ['Wifi', 'Điều hòa']),
    room(
        code: 'P102',
        floor: 1,
        status: RoomStatus.occupied,
        amenities: const ['Wifi']),
    room(
        code: 'P201',
        floor: 2,
        status: RoomStatus.maintenance,
        notes: 'Đang thay vòi nước'),
  ];

  test('no filters returns everything unchanged', () {
    expect(filterRooms(rooms), rooms);
  });

  test('query matches room code case-insensitively', () {
    expect(filterRooms(rooms, query: 'p101').map((r) => r.code), ['P101']);
    expect(filterRooms(rooms, query: 'P2').map((r) => r.code), ['P201']);
  });

  test('query matches floor and notes', () {
    expect(filterRooms(rooms, query: 'tầng 2').map((r) => r.code), ['P201']);
    expect(filterRooms(rooms, query: 'vòi nước').map((r) => r.code), ['P201']);
  });

  test('status filter keeps only matching status', () {
    expect(
      filterRooms(rooms, status: RoomStatus.occupied).map((r) => r.code),
      ['P102'],
    );
  });

  test('amenity filter requires exact membership', () {
    expect(
      filterRooms(rooms, amenity: 'Điều hòa').map((r) => r.code),
      ['P101'],
    );
    expect(
      filterRooms(rooms, amenity: 'Wifi').map((r) => r.code),
      ['P101', 'P102'],
    );
  });

  test('filters combine with AND semantics', () {
    expect(
      filterRooms(rooms, status: RoomStatus.available, amenity: 'Wifi')
          .map((r) => r.code),
      ['P101'],
    );
    expect(
      filterRooms(rooms, status: RoomStatus.occupied, amenity: 'Điều hòa'),
      isEmpty,
    );
  });

  test('empty query behaves like no query', () {
    expect(filterRooms(rooms, query: '   '), rooms);
  });
}
