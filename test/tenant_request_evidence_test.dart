import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/rooms/data/picked_image.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/request_evidence.dart';
import 'package:quan_li_nha_tro/features/tenant_requests/domain/tenant_request.dart';

void main() {
  PickedImage image(List<int> bytes, String mime) => PickedImage(
        bytes: Uint8List.fromList(bytes),
        filename: 'evidence',
        mimeType: mime,
      );
  test(
    'accepts supported image signatures; rejects spoofed type and oversized images',
    () {
      expect(evidenceExtension(image([255, 216, 255], 'image/jpeg')), 'jpg');
      expect(
        evidenceExtension(
          image([137, 80, 78, 71, 13, 10, 26, 10], 'image/png'),
        ),
        'png',
      );
      expect(
        evidenceExtension(image(ascii.encode('RIFF0000WEBP'), 'image/webp')),
        'webp',
      );
      expect(
        () => evidenceExtension(image([255, 216, 255], 'image/png')),
        throwsA(isA<TenantRequestValidationException>()),
      );
      expect(
        () => evidenceExtension(image([], 'image/png')),
        throwsA(isA<TenantRequestValidationException>()),
      );
      expect(
        () => evidenceExtension(
          image(List.filled(requestPhotoMaxBytes + 1, 0), 'image/png'),
        ),
        throwsA(isA<TenantRequestValidationException>()),
      );
    },
  );
  test(
    'limits photos to five and description to validated unicode characters',
    () {
      final photo = image([255, 216, 255], 'image/jpeg');
      validateEvidence(List.filled(5, photo));
      expect(
        () => validateEvidence(List.filled(6, photo)),
        throwsA(isA<TenantRequestValidationException>()),
      );
      expect(validateRequestDescription('    '), isNotNull);
      expect(validateRequestDescription('Rò rỉ nước'), isNull);
      expect(
        validateRequestDescription(List.filled(2000, '😀').join()),
        isNull,
      );
      expect(
        validateRequestDescription(List.filled(2001, 'a').join()),
        isNotNull,
      );
    },
  );
  test('idempotency ids are unique RFC4122 version4 UUIDs', () {
    final ids = List.generate(100, (_) => newRequestId());
    final pattern = RegExp(
      r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
    );
    expect(ids.every(pattern.hasMatch), isTrue);
    expect(ids.toSet().length, 100);
  });
  test(
    'request parser preserves old photos, new gallery and concurrency timestamp',
    () {
      final request = TenantRequest.fromJson({
        'id': 'r',
        'contract_id': 'c',
        'room_code': 'P1',
        'category': 'repair',
        'description': 'Vòi nước rò rỉ',
        'status': 'new',
        'created_at': '2026-11-06T01:00:00Z',
        'updated_at': '2026-11-06T01:01:00.123456Z',
        'photo_path': 'legacy.jpg',
        'photo_paths': ['legacy.jpg', 'second.png'],
        'events': [
          {
            'actor_name': 'Quản lý',
            'new_status': 'in_progress',
            'created_at': '2026-11-06T02:00:00Z',
            'reply_changed': true,
          },
        ],
      });
      expect(request.evidencePaths, ['legacy.jpg', 'second.png']);
      expect(
        request.version.toUtc().toIso8601String(),
        '2026-11-06T01:01:00.123456Z',
      );
      expect(request.events.single.replyChanged, isTrue);
    },
  );
  test('request parser reads feedback for the current resolution', () {
    final request = TenantRequest.fromJson({
      'id': 'r',
      'contract_id': 'c',
      'room_code': 'P1',
      'category': 'repair',
      'description': 'Vòi nước rò rỉ',
      'status': 'resolved',
      'created_at': '2026-11-06T01:00:00Z',
      'feedback': {
        'rating': 4,
        'comment': 'Đã xử lý nhanh',
        'submitted_at': '2026-11-07T01:00:00Z',
      },
    });
    expect(request.feedback?.rating, 4);
    expect(request.feedback?.comment, 'Đã xử lý nhanh');
    expect(
      request.feedback?.submittedAt.toUtc(),
      DateTime.utc(2026, 11, 7, 1),
    );
  });
}
