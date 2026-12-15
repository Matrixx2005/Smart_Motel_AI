import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/billing/data/billing_repository.dart';

void main() {
  test(
      'missing summary function reads paginated authorized data and counts legacy debt once',
      () async {
    final now = DateTime.now(), reads = <Uri>[];
    final start = DateTime(now.year, now.month, 1).toUtc();
    final before = DateTime(now.year, now.month - 1, 2).toUtc();
    final invoices = [
      for (var i = 0; i < 1000; i++)
        {
          'id': 'i$i',
          'contract_id': 'c$i',
          'subtotal': 100,
          'paid_amount': 0,
          'status': 'issued'
        },
      {
        'id': 'legacy1',
        'contract_id': 'old',
        'subtotal': 100,
        'paid_amount': 0,
        'status': 'issued'
      },
      {
        'id': 'legacy2',
        'contract_id': 'old',
        'subtotal': 100,
        'paid_amount': 200,
        'status': 'paid'
      },
      {
        'id': 'partial',
        'contract_id': 'partial',
        'subtotal': 100,
        'paid_amount': 25,
        'status': 'partially_paid'
      },
      {
        'id': 'void',
        'contract_id': 'void',
        'subtotal': 999999,
        'paid_amount': 0,
        'status': 'void'
      },
    ];
    final payments = [
      for (var i = 0; i < 500; i++)
        {
          'id': 'p$i',
          'amount': 1,
          'paid_at': start.add(const Duration(days: 1)).toIso8601String()
        },
      {'id': 'boundary', 'amount': 100, 'paid_at': start.toIso8601String()},
      {'id': 'previous', 'amount': 200, 'paid_at': before.toIso8601String()},
    ];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      dynamic response;
      if (request.uri.path.contains('/rpc/')) {
        request.response.statusCode = 404;
        response = {
          'code': 'PGRST202',
          'message':
              'Could not find function public.billing_financial_summary in schema cache'
        };
      } else {
        reads.add(request.uri);
        final q = request.uri.queryParameters;
        final isInvoice = request.uri.path.endsWith('/invoices');
        expect(
            q[isInvoice ? 'rooms.property_id' : 'invoices.rooms.property_id'],
            'eq.house-a');
        final rows = isInvoice
            ? invoices
            : payments.where((p) {
                final date = DateTime.parse(p['paid_at'] as String);
                final bounds = request.uri.queryParametersAll['paid_at']!;
                final from = DateTime.parse(bounds
                    .firstWhere((v) => v.startsWith('gte.'))
                    .substring(4));
                final until = DateTime.parse(
                    bounds.firstWhere((v) => v.startsWith('lt.')).substring(3));
                return !date.isBefore(from) && date.isBefore(until);
              }).toList();
        final offset = int.parse(q['offset'] ?? '0');
        final limit = int.parse(q['limit'] ?? '500');
        response = rows.skip(offset).take(limit).toList();
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response));
      await request.response.close();
    });
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'test-key');
    addTearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });
    final repo = BillingRepository(client);
    final stats = await repo.fetchDashboardStats('house-a');
    expect(stats.outstandingDebt, 100075);
    expect(stats.revenueThisMonth, 600);
    final series = await repo.fetchRevenueSeries(propertyId: 'house-a');
    expect(series.length, 6);
    expect(series.last.amount, 600);
    expect(series[series.length - 2].amount, 200);
    expect(reads.where((u) => u.path.endsWith('/invoices')).length, 6);
    expect(reads.where((u) => u.path.endsWith('/payments')).length, 4);
  });
  test('denied summary access is never bypassed by a fallback', () async {
    var reads = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!request.uri.path.contains('/rpc/')) reads++;
      request.response.statusCode = 403;
      request.response.headers.contentType = ContentType.json;
      request.response
          .write(jsonEncode({'code': '42501', 'message': 'permission denied'}));
      await request.response.close();
    });
    final client =
        SupabaseClient('http://127.0.0.1:${server.port}', 'test-key');
    addTearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });
    await expectLater(
        BillingRepository(client).fetchDashboardStats('other-house'),
        throwsA(isA<PostgrestException>()));
    expect(reads, 0);
  });
}
