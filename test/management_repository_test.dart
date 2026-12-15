import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/rooms/data/room_repository.dart';
import 'package:quan_li_nha_tro/features/rooms/data/picked_image.dart';
import 'package:quan_li_nha_tro/features/rooms/data/room_image_validation.dart';
import 'package:quan_li_nha_tro/features/tenants/data/tenant_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/data/contract_repository.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late List<Map<String, dynamic>> calls;
  bool rejectPhoto = false;
  setUp(() async {
    calls = [];
    rejectPhoto = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final bytes =
          await request.fold<List<int>>([], (all, b) => all..addAll(b));
      final path = request.uri.path;
      Map<String, dynamic> body = {};
      if (bytes.isNotEmpty &&
          request.headers.contentType?.mimeType == 'application/json') {
        body = Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
      }
      calls.add({
        'path': path,
        'method': request.method,
        'body': body,
        'query': request.uri.queryParameters
      });
      dynamic result = {};
      if (path.endsWith('/management_tenants')) {
        final offset = body['p_offset'] as int;
        result = [
          for (var i = offset; i < offset + 2 && i < 5; i++)
            {
              'id': 't$i',
              'owner_id': 'owner',
              'full_name': 'Tenant $i',
              'created_at': '2026-01-01T00:00:00Z'
            }
        ];
      } else if (path.endsWith('/rooms') && request.method == 'GET') {
        final offset = int.parse(request.uri.queryParameters['offset'] ?? '0');
        result = [
          for (var i = offset; i < offset + 2 && i < 5; i++)
            {
              'id': 'r$i',
              'property_id': 'p',
              'code': 'Room $i',
              'base_rent': 100,
              'status': 'available',
              'created_at': '2026-01-01T00:00:00Z'
            }
        ];
      } else if (path.endsWith('/contracts') && request.method == 'GET') {
        final offset = int.parse(request.uri.queryParameters['offset'] ?? '0');
        result = [
          for (var i = offset; i < offset + 2 && i < 5; i++)
            {
              'id': 'c$i',
              'room_id': 'r$i',
              'rooms': {'code': 'Room $i'},
              'start_date': '2026-01-01',
              'monthly_rent': 100,
              'deposit_amount': 0,
              'status': 'active'
            }
        ];
      } else if (path.endsWith('/management_register_photo') && rejectPhoto) {
        request.response.statusCode = 400;
        result = {'code': 'P0001', 'message': 'Metadata rejected'};
      } else if (path.contains('/storage/v1/object/')) {
        result = {'Key': 'room-photos/photo.jpg'};
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result));
      await request.response.close();
    });
    client = SupabaseClient('http://127.0.0.1:${server.port}', 'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test(
      'room/contract/tenant loaders follow actual page size, including server caps smaller than requested',
      () async {
    expect((await RoomRepository(client).fetchRooms('p')).map((r) => r.id),
        ['r0', 'r1', 'r2', 'r3', 'r4']);
    expect(
        (await ContractRepository(client).fetchContracts('p')).map((c) => c.id),
        ['c0', 'c1', 'c2', 'c3', 'c4']);
    expect((await TenantRepository(client).fetchTenants('p')).map((t) => t.id),
        ['t0', 't1', 't2', 't3', 't4']);
    final tenantCalls = calls
        .where((c) => (c['path'] as String).endsWith('/management_tenants'))
        .toList();
    expect(
        tenantCalls.map((c) => (c['body'] as Map)['p_offset']), [0, 2, 4, 5]);
    expect(tenantCalls.every((c) => (c['body'] as Map)['p_property_id'] == 'p'),
        isTrue);
  });
  test(
      'confirmed metadata failure removes uploaded file; successful upload registers exactly its path',
      () async {
    final image = PickedImage(
        bytes: Uint8List.fromList([255, 216, 255, 0]),
        filename: 'photo.jpg',
        mimeType: 'image/jpeg');
    rejectPhoto = true;
    await expectLater(
        RoomRepository(client).uploadPhoto(roomId: 'room', image: image),
        throwsA(isA<PostgrestException>()));
    expect(calls.where((c) => c['method'] == 'DELETE').length, 1);
    calls.clear();
    rejectPhoto = false;
    await RoomRepository(client).uploadPhoto(roomId: 'room', image: image);
    expect(calls.where((c) => c['method'] == 'DELETE'), isEmpty);
    final register = calls.singleWhere(
        (c) => (c['path'] as String).endsWith('/management_register_photo'));
    expect((register['body'] as Map)['p_path'], startsWith('room/'));
  });
  test('invalid room image is rejected before any network request', () async {
    await expectLater(
        RoomRepository(client).uploadPhoto(
            roomId: 'room',
            image: PickedImage(
                bytes: Uint8List.fromList([1, 2, 3]),
                filename: 'fake.jpg',
                mimeType: 'image/jpeg')),
        throwsFormatException);
    expect(calls, isEmpty);
    expect(
        () => validateRoomImage(PickedImage(
            bytes: Uint8List(0), filename: 'empty.png', mimeType: 'image/png')),
        throwsFormatException);
  });
  test(
      'management signature cannot submit tenant side or browser-generated signing time',
      () async {
    final repo = ContractRepository(client);
    await expectLater(
        repo.signContract(contractId: 'c', tenantSignature: 'fake'),
        throwsA(isA<Exception>()));
    expect(calls, isEmpty);
    await repo.signContract(contractId: 'c', landlordSignature: 'png');
    expect(calls.single['body'], {'p_contract_id': 'c', 'p_signature': 'png'});
  });
}
