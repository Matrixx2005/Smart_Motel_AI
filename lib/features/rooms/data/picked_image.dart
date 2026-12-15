import 'dart:typed_data';

/// Một ảnh người dùng vừa chọn từ máy/điện thoại, chưa upload.
class PickedImage {
  const PickedImage({
    required this.bytes,
    required this.filename,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String filename;
  final String mimeType;
}
