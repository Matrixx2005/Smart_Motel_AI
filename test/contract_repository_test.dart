import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/tenants/data/contract_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract_expiry.dart';

// Local PostgREST stand-in: tests never connect to the real Supabase project.
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late ContractRepository repository;
  late Map<String, dynamic> current;
  late List<Map<String, dynamic>> writes;
  late List<Uri> writeUris;
  late bool concurrentChange;
  final today = contractCalendarDay(DateTime.now());
  String date(DateTime d) => d.toIso8601String().split('T').first;

  setUp(() async {
    writes = [];
    writeUris = [];
    concurrentChange = false;
    current = {
      'id': 'c',
      'status': 'active',
      'start_date': '2020-01-01',
      'end_date': date(today.add(const Duration(days: 5))),
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      dynamic response;
      if (request.method == 'GET') {
        response = [current];
      } else {
        final payload = jsonDecode(body) as Map<String, dynamic>;
        writes.add(payload);
        writeUris.add(request.uri);
        if (request.method == 'PATCH') {
          response = concurrentChange
              ? <dynamic>[]
              : [
                  {'id': 'c'},
                ];
        } else {
          response = request.uri.path.endsWith('create_contract_with_tenant')
              ? 'c'
              : null;
        }
      }
      // maybeSingle on writes uses the object media type; GET uses an array.
      if (request.headers.value('accept')?.contains('vnd.pgrst.object') ??
          false) {
        if (response is List && response.isNotEmpty) response = response.single;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
    repository = ContractRepository(client);
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test('create writes optional deadline and still links the tenant', () async {
    final end = today.add(const Duration(days: 100));
    expect(
      await repository.createContract(
        roomId: 'r',
        tenantId: 't',
        startDate: today,
        endDate: end,
        monthlyRent: 1000,
        depositAmount: 0,
      ),
      'c',
    );
    expect(writes.single['p_end_date'], date(end));
    expect(writes.single['p_tenant_id'], 't');
    expect(writeUris.single.path, endsWith('/rpc/create_contract_with_tenant'));
  });
  test(
    'create without deadline keeps null and validates before writing',
    () async {
      await repository.createContract(
        roomId: 'r',
        tenantId: 't',
        startDate: today,
        monthlyRent: 1000,
        depositAmount: 0,
      );
      expect(writes.first['p_end_date'], isNull);
      writes.clear();
      await expectLater(
        repository.createContract(
          roomId: 'r',
          tenantId: 't',
          startDate: today,
          endDate: today.subtract(const Duration(days: 1)),
          monthlyRent: 1000,
          depositAmount: 0,
        ),
        throwsA(isA<ContractValidationException>()),
      );
      expect(writes, isEmpty);
    },
  );
  test(
    'renewal only writes deadline when rent omitted, guards active and old deadline',
    () async {
      final end = today.add(const Duration(days: 60));
      await repository.renewContract(contractId: 'c', endDate: end);
      expect(writes.single, {'end_date': date(end)});
      expect(writeUris.single.queryParameters['status'], 'eq.active');
      expect(
        writeUris.single.queryParameters['end_date'],
        'eq.${current['end_date']}',
      );
    },
  );
  test('renewal can change rent without writing status or ended_at', () async {
    await repository.renewContract(
      contractId: 'c',
      endDate: today.add(const Duration(days: 60)),
      monthlyRent: 2000,
    );
    expect(writes.single['monthly_rent'], 2000);
    expect(writes.single.containsKey('status'), isFalse);
    expect(writes.single.containsKey('ended_at'), isFalse);
  });
  test('renewal of undated contract uses null concurrency guard', () async {
    current['end_date'] = null;
    await repository.renewContract(
      contractId: 'c',
      endDate: today.add(const Duration(days: 60)),
    );
    expect(writeUris.single.queryParameters['end_date'], 'is.null');
  });
  test(
    'ended, shortened, past and negative-rent renewals do not write',
    () async {
      current['status'] = 'ended';
      await expectLater(
        repository.renewContract(
          contractId: 'c',
          endDate: today.add(const Duration(days: 60)),
        ),
        throwsA(isA<ContractValidationException>()),
      );
      current['status'] = 'active';
      for (final end in [today, today.add(const Duration(days: 4))]) {
        await expectLater(
          repository.renewContract(contractId: 'c', endDate: end),
          throwsA(isA<ContractValidationException>()),
        );
      }
      await expectLater(
        repository.renewContract(
          contractId: 'c',
          endDate: today.add(const Duration(days: 60)),
          monthlyRent: -1,
        ),
        throwsA(isA<ContractValidationException>()),
      );
      expect(writes, isEmpty);
    },
  );
  test('concurrent change fails instead of reporting false success', () async {
    concurrentChange = true;
    await expectLater(
      repository.renewContract(
        contractId: 'c',
        endDate: today.add(const Duration(days: 60)),
      ),
      throwsA(isA<ContractValidationException>()),
    );
  });
  test(
    'ending preserves agreed deadline and records actual ending separately',
    () async {
      await repository.endContract(contractId: 'c', endedAt: today);
      expect(writes.first, {'status': 'ended', 'ended_at': date(today)});
      // Everyone still living is marked as moved out on the same date.
      expect(writes[1], {'moved_out_at': date(today)});
    },
  );
}
