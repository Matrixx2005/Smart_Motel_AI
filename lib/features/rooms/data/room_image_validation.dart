import 'picked_image.dart';

String validateRoomImage(PickedImage image) {
  final b = image.bytes;
  if (b.isEmpty || b.length > 5 * 1024 * 1024) {
    throw const FormatException(
        'Mỗi ảnh phải có dung lượng từ 1 byte đến 5MB.');
  }
  if (image.mimeType == 'image/jpeg' &&
      b.length >= 3 &&
      b[0] == 255 &&
      b[1] == 216 &&
      b[2] == 255) {
    return 'jpg';
  }
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  if (image.mimeType == 'image/png' &&
      b.length >= 8 &&
      List.generate(8, (i) => b[i] == png[i]).every((v) => v)) {
    return 'png';
  }
  if (image.mimeType == 'image/webp' &&
      b.length >= 12 &&
      String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }
  throw const FormatException('Chọn ảnh JPG, PNG hoặc WebP hợp lệ.');
}
