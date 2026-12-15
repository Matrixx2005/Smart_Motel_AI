// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';
import '../../rooms/data/picked_image.dart';
import '../domain/request_evidence.dart';

Future<List<PickedImage>> pickRequestEvidence({
  required bool camera,
  required int remaining,
}) async {
  final done = Completer<List<PickedImage>>();
  final input = html.FileUploadInputElement()
    ..accept = 'image/jpeg,image/png,image/webp'
    ..multiple = !camera && remaining > 1;
  if (camera) input.setAttribute('capture', 'environment');
  Timer? cancelTimer;
  bool reading = false;
  void cancel(html.Event _) {
    if (!reading && !done.isCompleted) done.complete([]);
  }

  void focus(html.Event _) {
    cancelTimer = Timer(const Duration(seconds: 1), () {
      if (!reading && (input.files?.isEmpty ?? true) && !done.isCompleted) {
        done.complete([]);
      }
    });
  }

  input.addEventListener('cancel', cancel);
  html.window.addEventListener('focus', focus);
  final sub = input.onChange.listen((_) async {
    if (done.isCompleted) return;
    reading = true;
    try {
      final files = input.files ?? [];
      if (files.length > remaining) {
        throw TenantRequestValidationException(
          'Bạn chỉ có thể thêm $remaining ảnh nữa.',
        );
      }
      final images = <PickedImage>[];
      for (final file in files) {
        if (file.size < 1 || file.size > requestPhotoMaxBytes) {
          throw const TenantRequestValidationException('Mỗi ảnh tối đa 5MB.');
        }
        final reader = html.FileReader()..readAsArrayBuffer(file);
        await reader.onLoadEnd.first;
        if (reader.error != null) {
          throw const TenantRequestValidationException(
            'Không đọc được ảnh. Hãy chọn lại.',
          );
        }
        final result = reader.result;
        final bytes = result is Uint8List
            ? result
            : Uint8List.fromList(result as List<int>);
        final image = PickedImage(
          bytes: bytes,
          filename: file.name,
          mimeType: file.type,
        );
        evidenceExtension(image);
        images.add(image);
      }
      done.complete(images);
    } catch (error, stack) {
      done.completeError(error, stack);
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
