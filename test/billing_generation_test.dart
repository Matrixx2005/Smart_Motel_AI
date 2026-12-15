import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';

void main() {
  test(
      'generation uses a single transactional RPC per eligible contract and preserves failures',
      () async {
    final writes = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      dynamic data;
      if (request.method == 'GET') {
        data = [
          {
            'id': 'a',
            'status': 'active',
            'ended_at': null,
            'rooms': {'code': 'A', 'property_id': 'p'}
          },
          {
            'id': 'b',
            'status': 'ended',
            'ended_at': '2026-01-15',
            'rooms': {'code': 'B', 'property_id': 'p'}
          },
          {
            'id': 'old',
            'status': 'ended',
            'ended_at': '2025-12-31',
            'rooms': {'code': 'C', 'property_id': 'p'}
          },
        ];
      } else {
        writes.add(request.uri.path);
        final payload = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        expect(payload['p_period'], '2026-01-01');
        if (payload['p_contract_id'] == 'b') {
          request.response.statusCode = 400;
          data = {
            'code': 'P0001',
            'message': 'Thiếu chỉ số điện',
            'details': null,
            'hint': null
          };
        } else {
          data = {'invoice_id': 'i', 'already_exists': true};
        }
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(data));
      await request.response.close();
    });
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'test-key');
    addTearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });
    final property = Property.fromJson({
      'id': 'p',
      'name': 'Test',
      'owner_id': 'u',
      'default_billing_day': 1,
      'default_due_day': 10,
      'currency': 'VND',
      'created_at': '2026-01-01',
      'water_billing_method': 'per_m3'
    });
    final result = await BillingRepository(client).generateInvoicesForPeriod(
        property: property, periodMonth: DateTime(2026, 1, 20));
    expect(result.length, 2);
    expect(result.first.success, isTrue);
    expect(result.first.message, contains('không tạo trùng'));
    expect(result.last.success, isFalse);
    expect(result.last.message, 'Thiếu chỉ số điện');
    expect(writes, [
      '/rest/v1/rpc/generate_invoice_for_period',
      '/rest/v1/rpc/generate_invoice_for_period'
    ]);
  });
}
