// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
//
// Cài đặt THẬT cho web — mở hộp thoại chọn file của trình duyệt (trên
// điện thoại, trình duyệt tự đề nghị chụp ảnh bằng camera hoặc chọn
// từ thư viện ảnh). Dùng `dart:html` có sẵn trong Flutter SDK, KHÔNG
// cần thêm package mới trong `pubspec.yaml`.
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

import 'picked_image.dart';
import 'room_image_validation.dart';

const bool imagePickingSupported = true;

Future<List<PickedImage>> pickImages() async {
  final input = html.FileUploadInputElement()
    ..accept = 'image/jpeg,image/png,image/webp'
    ..multiple = true;
  final done = Completer<List<PickedImage>>();
  Timer? cancelTimer;
  var reading = false;
  void cancel(html.Event _) {
    if (!reading && !done.isCompleted) done.complete([]);
  }

  void focus(html.Event _) {
    cancelTimer?.cancel();
    cancelTimer = Timer(const Duration(seconds: 1), () {
      if (!reading && (input.files?.isEmpty ?? true) && !done.isCompleted) {
        done.complete([]);
      }
    });
  }

  input.addEventListener('cancel', cancel);
  html.window.addEventListener('focus', focus);
  final sub = input.onChange.listen((_) async {
    if (done.isCompleted || reading) return;
    reading = true;
    try {
      final images = <PickedImage>[];
      for (final file in input.files ?? <html.File>[]) {
        if (file.size < 1 || file.size > 5 * 1024 * 1024) {
          throw const FormatException(
              'Mỗi ảnh phải có dung lượng từ 1 byte đến 5MB.');
        }
        final reader = html.FileReader();
        final finished = reader.onLoadEnd.first;
        reader.readAsArrayBuffer(file);
        try {
          await finished.timeout(const Duration(seconds: 30));
        } on TimeoutException {
          reader.abort();
          throw const FormatException('Đọc ảnh quá lâu. Vui lòng chọn lại.');
        }
        if (reader.error != null || reader.result == null) {
          throw const FormatException('Không đọc được ảnh. Vui lòng chọn lại.');
        }
        final result = reader.result;
        final image = PickedImage(
            bytes: result is Uint8List
                ? result
                : Uint8List.fromList(result as List<int>),
            filename: file.name,
            mimeType: file.type);
        validateRoomImage(image);
        images.add(image);
      }
      done.complete(images);
    } catch (error, stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    }
  });
  try {
    input.click();
    return await done.future;
  } finally {
    cancelTimer?.cancel();
    await sub.cancel();
    input.removeEventListener('cancel', cancel);
    html.window.removeEventListener('focus', focus);
    input.remove();
  }
}
