import 'dart:math';

import '../../rooms/data/picked_image.dart';

class TenantRequestValidationException implements Exception {
  const TenantRequestValidationException(this.message);
  final String message;
  @override
  String toString() => message;
}

const requestPhotoLimit = 5;
const requestPhotoMaxBytes = 5 * 1024 * 1024;
const requestDescriptionMaxLength = 2000;

String? validateRequestDescription(String text) {
  final length = text.trim().runes.length;
  return length < 5 || length > requestDescriptionMaxLength
      ? 'Nội dung phải từ 5 đến 2.000 ký tự.'
      : null;
}

String evidenceExtension(PickedImage image) {
  final b = image.bytes;
  if (b.isEmpty || b.length > requestPhotoMaxBytes) {
    throw const TenantRequestValidationException(
      'Mỗi ảnh phải có dung lượng từ 1 byte đến 5MB.',
    );
  }
  final jpeg = b.length >= 3 && b[0] == 255 && b[1] == 216 && b[2] == 255;
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  final isPng =
      b.length >= 8 && List.generate(8, (i) => b[i] == png[i]).every((v) => v);
  final webp = b.length >= 12 &&
      String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(b.sublist(8, 12)) == 'WEBP';
  if (image.mimeType == 'image/jpeg' && jpeg) return 'jpg';
  if (image.mimeType == 'image/png' && isPng) return 'png';
  if (image.mimeType == 'image/webp' && webp) return 'webp';
  throw const TenantRequestValidationException(
    'Chỉ nhận ảnh JPG, PNG hoặc WebP hợp lệ.',
  );
}

void validateEvidence(List<PickedImage> images) {
  if (images.length > requestPhotoLimit) {
    throw const TenantRequestValidationException(
      'Tối đa 5 ảnh minh chứng mỗi yêu cầu.',
    );
  }
  for (final image in images) {
    evidenceExtension(image);
  }
}

String newRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class PortalRequestIdentity {
  const PortalRequestIdentity({
    required this.contractId,
    required this.roomCode,
    required this.phone,
  });
  final String contractId, roomCode, phone;
  Map<String, dynamic> get rpcParams => {
        'p_contract_id': contractId,
        'p_room_code': roomCode.trim(),
        'p_phone': phone.trim(),
      };
  @override
  bool operator ==(Object other) =>
      other is PortalRequestIdentity &&
      contractId == other.contractId &&
      roomCode == other.roomCode &&
      phone == other.phone;
  @override
  int get hashCode => Object.hash(contractId, roomCode, phone);
}
