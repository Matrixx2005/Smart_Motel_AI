import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/user_error.dart';
import '../../billing/application/payment_info_providers.dart';
import '../../billing/domain/payment_info.dart';
import '../../rooms/data/image_picker.dart';
import '../../rooms/data/picked_image.dart';

/// Giới hạn kích thước ảnh QR (ảnh được lưu trực tiếp trong cơ sở dữ liệu).
const maxQrBytes = 300 * 1024;

/// Kiểm tra ảnh QR và đổi thành data URL; ném [FormatException] nếu không hợp lệ.
String qrDataUrl(PickedImage image) {
  if (image.bytes.isEmpty || image.bytes.length > maxQrBytes) {
    throw const FormatException(
        'Ảnh QR tối đa khoảng 300 KB. Hãy chọn ảnh nhỏ hơn hoặc chụp lại màn hình mã QR.');
  }
  final mime = image.mimeType.toLowerCase();
  if (!const {'image/png', 'image/jpeg', 'image/webp'}.contains(mime)) {
    throw const FormatException('Ảnh QR phải là PNG, JPG hoặc WebP.');
  }
  return 'data:$mime;base64,${base64Encode(image.bytes)}';
}

Future<String> preparePaymentQr(PickedImage image) async {
  if (image.bytes.length <= maxQrBytes) return qrDataUrl(image);
  final codec = await ui.instantiateImageCodec(image.bytes);
  try {
    final frame = await codec.getNextFrame();
    final source = frame.image;
    try {
      final sourceRect = ui.Rect.fromLTWH(
        0,
        0,
        source.width.toDouble(),
        source.height.toDouble(),
      );
      for (final size in [960, 720, 540, 400]) {
        final longestSide =
            source.width >= source.height ? source.width : source.height;
        final scale = longestSide > size ? size / longestSide : 1.0;
        final width = (source.width * scale).round().clamp(1, size).toInt();
        final height = (source.height * scale).round().clamp(1, size).toInt();
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawImageRect(
          source,
          sourceRect,
          ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
        final picture = recorder.endRecording();
        try {
          final resized = await picture.toImage(width, height);
          try {
            final png =
                await resized.toByteData(format: ui.ImageByteFormat.png);
            if (png != null && png.lengthInBytes <= maxQrBytes) {
              final bytes = png.buffer.asUint8List(
                png.offsetInBytes,
                png.lengthInBytes,
              );
              return 'data:image/png;base64,${base64Encode(bytes)}';
            }
          } finally {
            resized.dispose();
          }
        } finally {
          picture.dispose();
        }
      }
    } finally {
      source.dispose();
    }
  } finally {
    codec.dispose();
  }
  throw const FormatException(
      'Ảnh vẫn quá lớn sau khi thu nhỏ. Hãy cắt ảnh sát mã QR rồi chọn lại.');
}

/// Chủ trọ nhập thông tin chuyển khoản và tải ảnh QR; hiện trên hóa đơn.
class PaymentInfoDialog extends ConsumerStatefulWidget {
  const PaymentInfoDialog({super.key, required this.propertyId});
  final String propertyId;
  @override
  ConsumerState<PaymentInfoDialog> createState() => _PaymentInfoDialogState();
}

class _PaymentInfoDialogState extends ConsumerState<PaymentInfoDialog> {
  final _form = GlobalKey<FormState>();
  final _bank = TextEditingController();
  final _number = TextEditingController();
  final _holder = TextEditingController();
  final _note = TextEditingController();
  String? _qr; // data URL mới chọn
  bool _clearQr = false, _loading = true, _busy = false, _picking = false;
  bool _loadFailed = false;
  String? _existingQr, _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_bank, _number, _holder, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await ref
          .read(paymentInfoRepositoryProvider)
          .fetch(widget.propertyId);
      if (!mounted) return;
      setState(() {
        _bank.text = info.bankName ?? '';
        _number.text = info.accountNumber ?? '';
        _holder.text = info.accountHolder ?? '';
        _note.text = info.transferNote ?? 'Phong {room} {period}';
        _existingQr = info.qrImage;
        _loading = false;
        _loadFailed = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error = _paymentError(error,
              fallback: 'Chưa tải được thông tin thanh toán. Hãy thử lại.');
        });
      }
    }
  }

  Future<void> _pickQr() async {
    if (_busy || _picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final images = await pickImages();
      if (!mounted || images.isEmpty) return;
      final url = await preparePaymentQr(images.first);
      if (!mounted) return;
      setState(() {
        _qr = url;
        _clearQr = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is FormatException
          ? error.message
          : userErrorMessage(error,
              fallback: 'Không đọc được ảnh. Hãy chọn ảnh khác.'));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  String _paymentError(Object error, {required String fallback}) {
    if (error is PostgrestException) {
      switch (error.code) {
        case 'PGRST202':
        case 'PGRST205':
        case '42883':
        case '42P01':
          return 'Máy chủ chưa mở được phần thông tin chuyển khoản. Hãy chạy repair_payment_info.sql trong Supabase SQL Editor của dự án đang dùng, rồi bấm Tải lại.';
        case '42501':
          return 'Chỉ chủ trọ hoặc quản lý của nhà trọ này mới được lưu thông tin chuyển khoản.';
        case 'PGRST301':
        case 'PGRST303':
          return 'Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại.';
        case '413':
          return 'Ảnh quá lớn để gửi. Hãy cắt ảnh sát mã QR rồi chọn lại.';
      }
    }
    return userErrorMessage(error, fallback: fallback);
  }

  String? _lengthError(String? value, int limit) =>
      (value ?? '').trim().runes.length > limit ? 'Tối đa $limit ký tự.' : null;

  Future<void> _save() async {
    if (_busy || _picking || _loadFailed || !_form.currentState!.validate()) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(paymentInfoRepositoryProvider).save(
            propertyId: widget.propertyId,
            bankName: _bank.text,
            accountNumber: _number.text,
            accountHolder: _holder.text,
            transferNote: _note.text,
            qrImage: _qr,
            clearQr: _clearQr,
          );
      if (mounted) {
        ref.invalidate(paymentInfoProvider(widget.propertyId));
        final messenger = ScaffoldMessenger.maybeOf(context);
        Navigator.pop(context);
        messenger?.showSnackBar(
            const SnackBar(content: Text('Đã lưu thông tin thanh toán.')));
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = _paymentError(error,
            fallback: 'Chưa lưu được. Hãy kiểm tra thông tin và thử lại.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shownQr = _clearQr ? null : (_qr ?? _existingQr);
    final bytes =
        shownQr == null ? null : PaymentInfo(qrImage: shownQr).qrBytes;
    return AlertDialog(
      title: const Text('Tài khoản nhận tiền & QR'),
      content: SizedBox(
        width: 460,
        child: _loading
            ? const LinearProgressIndicator()
            : _loadFailed
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      TextButton(
                        onPressed: () {
                          setState(() => _loading = true);
                          _load();
                        },
                        child: const Text('Tải lại'),
                      ),
                    ],
                  )
                : Form(
                    key: _form,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                              'Áp dụng cho tất cả hóa đơn của nhà trọ này. Người thuê chọn Chuyển khoản để xem tài khoản và QR. Nếu tắt "Hiện hóa đơn" ở cài đặt cổng người thuê thì thông tin này cũng được ẩn.'),
                          const SizedBox(height: 12),
                          TextFormField(
                              controller: _bank,
                              validator: (value) => _lengthError(value, 100),
                              enabled: !_busy,
                              decoration: const InputDecoration(
                                  labelText: 'Ngân hàng',
                                  border: OutlineInputBorder())),
                          const SizedBox(height: 12),
                          TextFormField(
                              controller: _number,
                              validator: (value) => _lengthError(value, 40),
                              enabled: !_busy,
                              decoration: const InputDecoration(
                                  labelText: 'Số tài khoản',
                                  border: OutlineInputBorder())),
                          const SizedBox(height: 12),
                          TextFormField(
                              controller: _holder,
                              validator: (value) => _lengthError(value, 100),
                              enabled: !_busy,
                              decoration: const InputDecoration(
                                  labelText: 'Tên chủ tài khoản',
                                  border: OutlineInputBorder())),
                          const SizedBox(height: 12),
                          TextFormField(
                              controller: _note,
                              validator: (value) => _lengthError(value, 200),
                              enabled: !_busy,
                              decoration: const InputDecoration(
                                  labelText: 'Nội dung chuyển khoản',
                                  helperText:
                                      'Dùng {room} cho mã phòng và {period} cho kỳ hóa đơn, ví dụ: Phong {room} {period}',
                                  border: OutlineInputBorder())),
                          const SizedBox(height: 16),
                          Text('Ảnh QR thanh toán',
                              style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 8),
                          if (bytes != null)
                            Center(
                                child: Image.memory(bytes,
                                    width: 180,
                                    height: 180,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Text(
                                        'Không đọc được ảnh QR này.')))
                          else
                            const Text('Chưa có ảnh QR.'),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, children: [
                            OutlinedButton.icon(
                                onPressed: _busy || _picking ? null : _pickQr,
                                icon: const Icon(AppIcons.uploadFile),
                                label: Text(bytes == null
                                    ? 'Tải ảnh QR'
                                    : 'Đổi ảnh QR')),
                            if (bytes != null)
                              TextButton(
                                  onPressed: _busy || _picking
                                      ? null
                                      : () => setState(() {
                                            _qr = null;
                                            _clearQr = true;
                                          }),
                                  child: const Text('Xóa ảnh QR')),
                          ]),
                          if (_picking) const LinearProgressIndicator(),
                          const Text(
                              'Dùng QR nhận tiền không đặt sẵn số tiền. Kiểm tra QR khớp với tài khoản ở trên trước khi lưu.'),
                          const Text(
                              'PNG/JPG/WebP, tối đa 5 MB. Ảnh lớn sẽ được thu nhỏ khi chọn.',
                              style: TextStyle(fontSize: 12)),
                          if (_error != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: SelectableText(_error!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error))),
                        ],
                      ),
                    ),
                  ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Hủy')),
        FilledButton(
            onPressed:
                _busy || _loading || _loadFailed || _picking ? null : _save,
            child: Text(_busy ? 'Đang lưu…' : 'Lưu thông tin')),
      ],
    );
  }
}
