// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

import '../../rooms/data/picked_image.dart';

const bool meterPhotoSupported = true;

/// Cạnh dài tối đa sau khi thu nhỏ: đủ đọc rõ số trên đồng hồ.
const _maxSide = 1600;

Future<PickedImage?> pickMeterPhoto() async {
  final input = html.FileUploadInputElement()..accept = 'image/*';
  // Điện thoại mở thẳng camera sau; máy tính vẫn hiện hộp chọn file.
  input.setAttribute('capture', 'environment');
  final picked = Completer<html.File?>();
  Timer? cancelTimer;
  void cancel(html.Event _) {
    if (!picked.isCompleted) picked.complete(null);
  }

  void focus(html.Event _) {
    cancelTimer?.cancel();
    cancelTimer = Timer(const Duration(seconds: 2), () {
      if ((input.files?.isEmpty ?? true) && !picked.isCompleted) {
        picked.complete(null);
      }
    });
  }

  input.addEventListener('cancel', cancel);
  html.window.addEventListener('focus', focus);
  final sub = input.onChange.listen((_) {
    final files = input.files;
    if (!picked.isCompleted) {
      picked.complete(files == null || files.isEmpty ? null : files.first);
    }
  });
  html.File? file;
  try {
    input.click();
    file = await picked.future;
  } finally {
    cancelTimer?.cancel();
    await sub.cancel();
    input.removeEventListener('cancel', cancel);
    html.window.removeEventListener('focus', focus);
    input.remove();
  }
  if (file == null) return null;
  if (file.size > 30 * 1024 * 1024) {
    throw const FormatException('Ảnh quá lớn (trên 30MB). Vui lòng chụp lại.');
  }
  return _shrink(file);
}

Future<PickedImage> _shrink(html.File file) async {
  final url = html.Url.createObjectUrlFromBlob(file);
  try {
    final img = html.ImageElement();
    final loaded = Future.any([
      img.onLoad.first.then((_) => true),
      img.onError.first.then((_) => false),
    ]);
    img.src = url;
    final ok = await loaded.timeout(const Duration(seconds: 30),
        onTimeout: () => false);
    final w = img.naturalWidth, h = img.naturalHeight;
    if (!ok || w == 0 || h == 0) {
      throw const FormatException(
          'Không đọc được ảnh. Hãy chụp lại hoặc chọn ảnh JPG/PNG.');
    }
    final scale = w > h
        ? (w > _maxSide ? _maxSide / w : 1.0)
        : (h > _maxSide ? _maxSide / h : 1.0);
    final cw = (w * scale).round(), ch = (h * scale).round();
    final canvas = html.CanvasElement(width: cw, height: ch);
    canvas.context2D.drawImageScaled(img, 0, 0, cw, ch);
    final blob = await canvas.toBlob('image/jpeg', 0.82);
    final reader = html.FileReader()..readAsArrayBuffer(blob);
    await reader.onLoadEnd.first;
    final result = reader.result;
    if (result == null) {
      throw const FormatException('Không đọc được ảnh. Vui lòng chụp lại.');
    }
    final bytes =
        result is Uint8List ? result : Uint8List.fromList(result as List<int>);
    return PickedImage(
        bytes: bytes, filename: 'meter.jpg', mimeType: 'image/jpeg');
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
