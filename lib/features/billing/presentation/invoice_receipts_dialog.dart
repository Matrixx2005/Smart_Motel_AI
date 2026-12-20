import '../../../core/utils/money_input.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/user_error.dart';
import '../../rooms/data/picked_image.dart';
import '../../tenant_requests/data/evidence_picker.dart';
import '../../tenant_requests/domain/request_evidence.dart';

Future<PickedImage?> pickInvoiceReceiptImage() async {
  final photos = await pickRequestEvidence(camera: false, remaining: 1);
  if (photos.isEmpty) return null;
  final photo = photos.single;
  if (photo.bytes.length > 2 * 1024 * 1024) {
    throw const TenantRequestValidationException('Ảnh tối đa 2 MB.');
  }
  return photo;
}

class InvoiceReceiptsDialog extends ConsumerStatefulWidget {
  const InvoiceReceiptsDialog({
    super.key,
    required this.invoiceId,
    required this.remaining,
    this.manage = false,
    this.onChanged,
    this.initialImage,
  });

  final String invoiceId;
  final int remaining;
  final bool manage;
  final VoidCallback? onChanged;
  final PickedImage? initialImage;

  @override
  ConsumerState<InvoiceReceiptsDialog> createState() =>
      _InvoiceReceiptsDialogState();
}

class _InvoiceReceiptsDialogState extends ConsumerState<InvoiceReceiptsDialog> {
  final _amount = TextEditingController();
  late Future<List<Map<String, dynamic>>> _receipts;
  PickedImage? _image;
  bool _busy = false;
  String? _error;
  String? _requestId;
  int? _requestedAmount;

  @override
  void initState() {
    super.initState();
    _image = widget.initialImage;
    if (widget.remaining > 0) _amount.text = formatMoneyInput(widget.remaining);
    _receipts = _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load([String? id]) async {
    final rows = await ref.read(supabaseClientProvider).rpc(
      'invoice_receipts',
      params: {
        'p_invoice': widget.invoiceId,
        'p_manage': widget.manage,
        if (id != null) 'p_receipt': id,
      },
    ) as List;
    return rows.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is TenantRequestValidationException
            ? error.message
            : userErrorMessage(error,
                fallback: 'Chưa xử lý được biên lai. Vui lòng thử lại.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick() => _run(() async {
        final photo = await pickInvoiceReceiptImage();
        if (!mounted || photo == null) return;
        setState(() {
          _image = photo;
          _requestId = null;
        });
      });

  Future<void> _submit() => _run(() async {
        final amount = parseMoney(_amount.text);
        final image = _image;
        if (amount == null || amount <= 0 || amount > widget.remaining) {
          throw const TenantRequestValidationException(
              'Nhập số tiền lớn hơn 0 và không vượt số còn nợ.');
        }
        if (image == null) {
          throw const TenantRequestValidationException('Chọn ảnh biên lai.');
        }
        if (_requestId == null || _requestedAmount != amount) {
          _requestId = newRequestId();
          _requestedAmount = amount;
        }
        await ref
            .read(supabaseClientProvider)
            .rpc('submit_invoice_receipt', params: {
          'p_invoice': widget.invoiceId,
          'p_receipt': _requestId,
          'p_amount': amount,
          'p_image': base64Encode(image.bytes),
        });
        if (!mounted) return;
        setState(() {
          _image = null;
          _requestId = null;
          _receipts = _load();
        });
        widget.onChanged?.call();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Đã gửi minh chứng. Vui lòng chờ chủ trọ xác nhận khoản thanh toán.'),
        ));
      });

  Future<void> _open(Map<String, dynamic> receipt) => _run(() async {
        final id = receipt['id'] as String;
        final details = await _load(id);
        if (!mounted) return;
        if (details.isEmpty) {
          throw const TenantRequestValidationException(
              'Không tìm thấy biên lai.');
        }
        final item = details.single;
        final image = base64Decode(
            (item['image'] as String).replaceAll(RegExp(r'\s'), ''));
        final amount = formatCurrency((item['amount'] as num).toInt());
        final decision = await showDialog<_ReviewDecision>(
          context: context,
          builder: (_) => _ReceiptDetails(
            title: 'Biên lai $amount',
            image: Image.memory(image,
                errorBuilder: (_, __, ___) =>
                    const Text('Không hiển thị được ảnh biên lai.')),
            review: widget.manage && item['status'] == 'pending',
          ),
        );
        if (!mounted || decision == null) return;
        await ref
            .read(supabaseClientProvider)
            .rpc('review_invoice_receipt', params: {
          'p_invoice': widget.invoiceId,
          'p_receipt': id,
          'p_approve': decision.approve,
          'p_reason': decision.reason,
        });
        if (!mounted) return;
        setState(() => _receipts = _load());
        if (decision.approve) widget.onChanged?.call();
      });

  String _status(Object? status) => switch (status) {
        'pending' => 'Chờ đối soát',
        'approved' => 'Đã xác nhận',
        'rejected' => 'Đã từ chối',
        'reversed' => 'Khoản thu đã được xóa',
        _ => 'Chưa rõ trạng thái',
      };

  @override
  Widget build(BuildContext context) => AlertDialog(
        title:
            Text(widget.manage ? 'Đối soát biên lai' : 'Biên lai chuyển khoản'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FutureBuilder(
                  future: _receipts,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) {
                      return Text(userErrorMessage(snapshot.error,
                          fallback: 'Chưa tải được biên lai.'));
                    }
                    final rows = snapshot.data!;
                    final canSend = !widget.manage &&
                        widget.remaining > 0 &&
                        !rows.any((r) => r['status'] == 'pending');
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!widget.manage &&
                            rows.any((r) => r['status'] == 'pending'))
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text(
                                'Minh chứng đang chờ chủ trọ xác nhận. Bạn có thể mở biên lai bên dưới để kiểm tra; không cần gửi lại.'),
                          ),
                        if (rows.isEmpty) const Text('Chưa có biên lai.'),
                        for (final receipt in rows)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(formatCurrency(
                                (receipt['amount'] as num).toInt())),
                            subtitle: Text([
                              _status(receipt['status']),
                              if (receipt['reason'] case final String reason)
                                reason,
                            ].join(' • ')),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _busy ? null : () => _open(receipt),
                          ),
                        if (canSend) ...[
                          const SizedBox(height: 12),
                          const Text(
                              'Gửi biên lai sau khi đã chuyển tiền để chủ trọ kiểm tra và xác nhận.'),
                          TextField(
                            controller: _amount,
                            inputFormatters: const [MoneyInputFormatter()],
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Số tiền đã chuyển (đ)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _pick,
                            icon: const Icon(Icons.attach_file),
                            label: Text(_image == null
                                ? 'Chọn ảnh biên lai (tối đa 2 MB)'
                                : 'Đổi ảnh biên lai'),
                          ),
                          if (_image case final PickedImage image)
                            Image.memory(image.bytes,
                                height: 120,
                                errorBuilder: (_, __, ___) =>
                                    const Text('Không hiển thị được ảnh.')),
                          FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: const Text('Gửi biên lai'),
                          ),
                        ],
                      ],
                    );
                  },
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final String error)
                  Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => setState(() => _receipts = _load()),
            child: const Text('Tải lại'),
          ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      );
}

class _ReviewDecision {
  const _ReviewDecision(this.approve, [this.reason]);
  final bool approve;
  final String? reason;
}

class _ReceiptDetails extends StatefulWidget {
  const _ReceiptDetails({
    required this.title,
    required this.image,
    required this.review,
  });
  final String title;
  final Widget image;
  final bool review;

  @override
  State<_ReceiptDetails> createState() => _ReceiptDetailsState();
}

class _ReceiptDetailsState extends State<_ReceiptDetails> {
  final _reason = TextEditingController();
  bool _rejecting = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                widget.image,
                if (widget.review && !_rejecting)
                  const Text(
                      'Kiểm tra tài khoản ngân hàng trước khi xác nhận đã nhận tiền.'),
                if (_rejecting)
                  TextField(
                    controller: _reason,
                    onChanged: (_) => setState(() {}),
                    maxLength: 300,
                    decoration:
                        const InputDecoration(labelText: 'Lý do từ chối'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
          if (widget.review && !_rejecting) ...[
            TextButton(
              onPressed: () => setState(() => _rejecting = true),
              child: const Text('Từ chối'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, const _ReviewDecision(true)),
              child: const Text('Xác nhận đã nhận tiền'),
            ),
          ],
          if (_rejecting)
            FilledButton(
              onPressed: _reason.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context, _ReviewDecision(false, _reason.text.trim())),
              child: const Text('Gửi lý do từ chối'),
            ),
        ],
      );
}
