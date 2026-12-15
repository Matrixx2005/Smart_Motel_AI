import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/core/utils/user_error.dart';
import 'package:quan_li_nha_tro/features/properties/data/property_repository.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late List<Map<String, dynamic>> calls;
  var missing = false, arrayResponse = false;
  final property = {
    'id': 'house',
    'name': 'Nhà mới',
    'owner_id': 'owner',
    'default_billing_day': 1,
    'default_due_day': 10,
    'currency': 'VND',
    'created_at': '2026-01-01T00:00:00Z'
  };
  setUp(() async {
    missing = false;
    arrayResponse = false;
    calls = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = jsonDecode(await utf8.decoder.bind(req).join());
      dynamic response;
      if (req.uri.path.endsWith('/token')) {
        final payload = base64Url
            .encode(utf8.encode(jsonEncode({
              'sub': 'owner',
              'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600
            })))
            .replaceAll('=', '');
        response = {
          'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.signature',
          'refresh_token': 'refresh',
          'token_type': 'bearer',
          'expires_in': 3600,
          'user': {
            'id': 'owner',
            'aud': 'authenticated',
            'app_metadata': {},
            'user_metadata': {},
            'created_at': '2026-01-01T00:00:00Z'
          }
        };
      } else {
        calls.add({'path': req.uri.path, 'body': body});
        if (missing) {
          req.response.statusCode = 404;
          response = {
            'code': 'PGRST202',
            'message':
                'Could not find create_property_with_owner in schema cache'
          };
        } else {
          response = arrayResponse ? [property] : property;
        }
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(response));
      await req.response.close();
    });
    client = SupabaseClient('http://127.0.0.1:${server.port}', 'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    await client.auth.signInWithPassword(
        email: 'owner@example.invalid', password: 'test-password');
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });
  test(
      'property creation uses the atomic RPC, trims fields and accepts one-row response forms',
      () async {
    final repo = PropertyRepository(client);
    expect((await repo.createProperty(name: ' Nhà mới ', address: '  ')).id,
        'house');
    expect(calls.single['path'], '/rest/v1/rpc/create_property_with_owner');
    expect(calls.single['body'], {
      'p_name': 'Nhà mới',
      'p_address': null,
      'p_billing_day': 1,
      'p_due_day': 10
    });
    arrayResponse = true;
    expect((await repo.createProperty(name: 'Nhà mới')).id, 'house');
  });
  test(
      'missing backend produces actionable localized feedback without attempting unsafe table inserts',
      () async {
    missing = true;
    try {
      await PropertyRepository(client).createProperty(name: 'Nhà mới');
      fail('Must report missing function');
    } on PropertyCreationException catch (error) {
      expect(userErrorMessage(error),
          contains('Chưa kích hoạt chức năng tạo nhà trọ'));
      expect(userErrorMessage(error), isNot(contains('PGRST')));
    }
    expect(calls.length, 1);
    expect(calls.single['path'], '/rest/v1/rpc/create_property_with_owner');
  });
  test('invalid inputs are rejected before contacting the server', () async {
    await expectLater(PropertyRepository(client).createProperty(name: ' '),
        throwsA(isA<PropertyCreationException>()));
    expect(calls, isEmpty);
  });
}
