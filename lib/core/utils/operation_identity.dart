import 'dart:convert';
import 'dart:math';

/// Keep one identity for an unchanged form, including retries after a lost response.
class OperationIdentity {
  String? _payload;
  String? _id;

  String forPayload(List<Object?> values) {
    final payload = jsonEncode(values);
    if (_id == null || _payload != payload) {
      _payload = payload;
      _id = newOperationId();
    }
    return _id!;
  }
}

String newOperationId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
