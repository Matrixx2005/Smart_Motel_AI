import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/app_theme.dart';

/// Ô ký tên bằng tay (vẽ bằng ngón tay/chuột) — dùng cho ký hợp đồng
/// điện tử (`ContractRepository.signContract`) và biên bản bàn giao
/// (`HandoverRepository`). Không dùng package bên ngoài: tự vẽ bằng
/// `CustomPainter` + xuất ảnh qua `RenderRepaintBoundary`, tránh phải
/// `flutter pub get` thêm (giống cách `csv_export.dart`/`invoice_print.dart`
/// tránh thêm package bằng kỹ thuật có sẵn trong SDK).
///
/// Dùng qua `SignaturePad.show(context)` — trả về ảnh PNG mã hóa
/// base64 (bắt đầu bằng `data:image/png;base64,`, xem
/// `SignatureImage.toBase64Png`/`fromBase64Png`) nếu người dùng bấm
/// "Lưu chữ ký", hoặc `null` nếu bấm Hủy/chưa ký gì mà bấm Lưu.
class SignaturePad extends StatefulWidget {
  const SignaturePad({super.key, required this.title});

  final String title;

  /// Hiện dialog ký tên toàn màn hình nhỏ, trả về base64 PNG hoặc null.
  static Future<String?> show(BuildContext context, {required String title}) {
    return showDialog<String>(
      context: context,
      builder: (_) => Dialog(
        child: SizedBox(
          width: 480,
          height: 420,
          child: SignaturePad(title: title),
        ),
      ),
    );
  }

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  final List<List<Offset>> _strokes = [];
  final GlobalKey _boundaryKey = GlobalKey();
  bool _exporting = false;

  bool get _isEmpty => _strokes.isEmpty || _strokes.every((s) => s.isEmpty);

  void _onPanStart(DragStartDetails details) {
    setState(() => _strokes.add([details.localPosition]));
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() => _strokes.last.add(details.localPosition));
  }

  void _clear() => setState(() => _strokes.clear());

  Future<void> _save() async {
    if (_isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng ký tên trước khi lưu.')),
      );
      return;
    }
    setState(() => _exporting = true);
    try {
      final boundary = _boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw Exception('Không xuất được ảnh chữ ký.');
      final base64 =
          'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}';
      if (mounted) Navigator.pop(context, base64);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Ký bằng chuột hoặc ngón tay vào khung bên dưới.',
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 12)),
          const SizedBox(height: 12),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: context.colors.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: RepaintBoundary(
                  key: _boundaryKey,
                  child: Container(
                    color: Colors.white,
                    child: GestureDetector(
                      onPanStart: _onPanStart,
                      onPanUpdate: _onPanUpdate,
                      child: CustomPaint(
                        painter: _SignaturePainter(_strokes),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton.icon(
                onPressed: _clear,
                icon: const Icon(AppIcons.clear, size: 18),
                label: const Text('Xóa'),
              ),
              const Spacer(),
              TextButton(
                onPressed: _exporting ? null : () => Navigator.pop(context),
                child: const Text('Hủy'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _exporting ? null : _save,
                child: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Lưu chữ ký'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      for (var i = 0; i < stroke.length - 1; i++) {
        canvas.drawLine(stroke[i], stroke[i + 1], paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}

/// Hiển thị một chữ ký đã lưu (base64 PNG) dạng ảnh nhỏ — dùng trong
/// `ContractCard`/`HandoverDialog` để xem lại chữ ký đã ký.
class SignatureThumbnail extends StatelessWidget {
  const SignatureThumbnail({super.key, required this.base64Png});

  final String base64Png;

  @override
  Widget build(BuildContext context) {
    final commaIndex = base64Png.indexOf(',');
    final data =
        commaIndex == -1 ? base64Png : base64Png.substring(commaIndex + 1);
    final Uint8List bytes;
    try {
      bytes = base64Decode(data);
    } catch (_) {
      return const SizedBox.shrink();
    }
    return Container(
      height: 60,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        border: Border.all(color: context.colors.border),
        borderRadius: BorderRadius.circular(6),
        color: Colors.white,
      ),
      child: Image.memory(bytes, fit: BoxFit.contain),
    );
  }
}
