import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/rooms/data/picked_image.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/tenant_requests_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/data/tenant_request_portal_repository.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/request_evidence.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late TenantRequestsRepository owner;
  late TenantRequestPortalRepository tenant;
  late List<({String path, Map<String, dynamic> body})> calls;
  late bool duplicate, resume, failUpload, conflict;
  const identity = PortalRequestIdentity(
    contractId: '00000000-0000-4000-8000-000000000001',
    roomCode: 'P1',
    phone: '0900000001',
  );
  final photo = PickedImage(
    bytes: Uint8List.fromList([255, 216, 255]),
    filename: 'photo.jpg',
    mimeType: 'image/jpeg',
  );
  const attempt = '00000000-0000-4000-8000-000000000002';
  final version = DateTime.utc(2026, 11, 6, 1, 2, 3, 456, 789);
  setUp(() async {
    calls = [];
    duplicate = false;
    resume = false;
    failUpload = false;
    conflict = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final bytes = await req.fold<List<int>>([], (all, b) => all..addAll(b));
      final rpc = req.uri.path.contains('/rpc/');
      final body = rpc
          ? Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map)
          : <String, dynamic>{};
      calls.add((path: req.uri.path, body: body));
      dynamic response = <String, dynamic>{};
      if (req.uri.path.endsWith('tenant_requests_list')) {
        response = {'items': [], 'total': 43};
      }
      if (req.uri.path.endsWith('tenant_request_counts')) {
        response = {'new': 2, 'in_progress': 1, 'resolved': 3};
      }
      if (req.uri.path.endsWith('tenant_request_update')) {
        if (conflict) {
          req.response.statusCode = 400;
          response = {
            'code': 'P0001',
            'message': 'Yêu cầu vừa được người khác cập nhật.',
          };
        } else {
          response = {'ok': true};
        }
      }
      if (req.uri.path.endsWith('tenant_portal_begin_request')) {
        response = duplicate
            ? {'already_submitted': true, 'request_id': 'saved'}
            : {
                'batch_id': 'batch',
                'photo_paths': (body['p_extensions'] as List).isEmpty
                    ? []
                    : ['evidence/allowed.jpg'],
                'uploaded_paths': resume ? ['evidence/allowed.jpg'] : [],
              };
      }
      if (req.uri.path.contains('/storage/')) {
        if (failUpload) {
          req.response.statusCode = 400;
          response = {
            'statusCode': '400',
            'error': 'bad_upload',
            'message': 'Upload failed',
          };
        } else {
          response = {'Key': 'tenant-request-photos/evidence/allowed.jpg'};
        }
      }
      if (req.uri.path.endsWith('tenant_portal_submit_request_v2')) {
        response = {'ok': true, 'message': 'Đã gửi'};
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(response));
      await req.response.close();
    });
    client = SupabaseClient('http://127.0.0.1:${server.port}', 'test-anon');
    owner = TenantRequestsRepository(client);
    tenant = TenantRequestPortalRepository(client);
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });
  Future<String> send(List<PickedImage> photos) => tenant.submit(
        identity: identity,
        clientRequestId: attempt,
        category: TenantRequestCategory.repair,
        description: 'Vòi nước rò rỉ',
        photos: photos,
      );
  test(
    'status update never writes a stale reply; reply update never writes old status',
    () async {
      await owner.updateStatus(
        requestId: 'r',
        expectedUpdatedAt: version,
        status: TenantRequestStatus.inProgress,
      );
      expect(calls.single.body.containsKey('p_reply'), isFalse);
      expect(
        calls.single.body['p_expected_updated_at'],
        version.toIso8601String(),
      );
      calls.clear();
      await owner.updateReply(
        requestId: 'r',
        expectedUpdatedAt: version,
        reply: '  Đã hẹn thợ sửa  ',
      );
      expect(calls.single.body['p_reply'], 'Đã hẹn thợ sửa');
      expect(calls.single.body['p_edit_reply'], isTrue);
      expect(calls.single.body.containsKey('p_status'), isFalse);
    },
  );
  test('stale update surfaces conflict rather than false success', () async {
    conflict = true;
    await expectLater(
      owner.updateStatus(
        requestId: 'r',
        expectedUpdatedAt: version,
        status: TenantRequestStatus.resolved,
      ),
      throwsA(isA<PostgrestException>()),
    );
  });
  test('list filtering and pagination occur server-side', () async {
    final page = await owner.fetchRequests(
      'p',
      query: const TenantRequestQuery(
        status: TenantRequestStatus.new_,
        category: TenantRequestCategory.repair,
        search: ' P1 ',
        page: 2,
      ),
    );
    expect(page.total, 43);
    expect(calls.single.body, {
      'p_property_id': 'p',
      'p_status': 'new',
      'p_category': 'repair',
      'p_search': 'P1',
      'p_offset': 40,
      'p_limit': 20,
    });
  });
  test(
    'upload begins only after verification, then finalizes exact contract and reservation',
    () async {
      expect(await send([photo]), 'Đã gửi');
      expect(calls.map((c) => c.path).toList(), [
        '/rest/v1/rpc/tenant_portal_begin_request',
        '/storage/v1/object/tenant-request-photos/evidence/allowed.jpg',
        '/rest/v1/rpc/tenant_portal_submit_request_v2',
      ]);
      expect(calls.first.body['p_contract_id'], identity.contractId);
      expect(calls.last.body['p_batch_id'], 'batch');
      expect(calls.last.body.containsKey('p_photo_path'), isFalse);
      expect(calls.last.body['p_client_request_id'], attempt);
    },
  );
  test('duplicate submission skips upload and finalization', () async {
    duplicate = true;
    await send([photo]);
    expect(calls.length, 1);
  });
  test('retry reuses uploaded slots without uploading again', () async {
    resume = true;
    await send([photo]);
    expect(calls.length, 2);
    expect(calls.last.path, endsWith('tenant_portal_submit_request_v2'));
  });
  test('failed upload never submits an incomplete request', () async {
    failUpload = true;
    await expectLater(send([photo]), throwsA(isA<StorageException>()));
    expect(
      calls.any((c) => c.path.endsWith('tenant_portal_submit_request_v2')),
      isFalse,
    );
  });
  test(
    'text-only requests still get a validated idempotent reservation',
    () async {
      await send([]);
      expect(calls.length, 2);
      expect(calls.first.body['p_extensions'], isEmpty);
    },
  );
  test('invalid images or descriptions are rejected before network', () async {
    await expectLater(
      send(List.filled(6, photo)),
      throwsA(isA<TenantRequestValidationException>()),
    );
    await expectLater(
      tenant.submit(
        identity: identity,
        clientRequestId: attempt,
        category: TenantRequestCategory.other,
        description: ' ',
        photos: [],
      ),
      throwsA(isA<TenantRequestValidationException>()),
    );
    expect(calls, isEmpty);
  });
}
