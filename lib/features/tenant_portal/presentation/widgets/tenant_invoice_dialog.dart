import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/file_download.dart';
import '../../../billing/data/invoice_html_builder.dart';
import '../../../billing/data/invoice_print.dart';
import '../../../billing/domain/invoice.dart';
import '../../../billing/domain/payment_info.dart';
import '../../../billing/presentation/invoice_receipts_dialog.dart';
import '../../../tenant_requests/domain/request_evidence.dart';
import '../../domain/tenant_portal_data.dart';
import '../../domain/tenant_invoice_timing.dart';
import 'tenant_portal_contract_summary.dart' show fmtDate;

/// Chuyển hóa đơn của cổng người thuê sang mô hình in hóa đơn dùng chung.
InvoiceView portalInvoiceToView(TenantPortalInvoice invoice, String roomCode) =>
    InvoiceView(
      id: invoice.id,
      contractId: '',
      roomId: '',
      roomCode: roomCode,
      periodMonth: invoice.periodMonth,
      issueDate: invoice.issueDate,
      dueDate: invoice.dueDate,
      subtotal: invoice.subtotal,
      previousBalance: invoice.previousBalance,
      total: invoice.total,
      paidAmount: invoice.paidAmount,
      status: invoice.status,
      items: [
        for (final i in invoice.items)
          InvoiceItem(
            id: '',
            itemType: i.itemType,
            description: i.description,
            quantity: i.quantity,
            unitPrice: i.unitPrice,
            amount: i.amount,
          ),
      ],
    );

/// Số tiền mỗi người ở trả nếu chia đều phần còn lại (làm tròn lên).
int equalShare(int amount, int people) =>
    people <= 1 ? amount : (amount / people).ceil();

/// Xem hóa đơn đầy đủ (kèm thông tin chuyển khoản và QR), in/lưu PDF hoặc tải ảnh.
class TenantInvoiceDialog extends StatefulWidget {
  const TenantInvoiceDialog({
    super.key,
    required this.invoice,
    required this.roomCode,
    required this.propertyName,
    this.propertyAddress,
    this.tenantNames,
    this.payment,
    this.occupantCount = 1,
    this.showReceipts = false,
    this.initialBankTransfer = false,
  });

  final TenantPortalInvoice invoice;
  final String roomCode;
  final String propertyName;
  final String? propertyAddress;
  final String? tenantNames;
  final PaymentInfo? payment;
  final int occupantCount;
  final bool showReceipts;
  final bool initialBankTransfer;

  @override
  State<TenantInvoiceDialog> createState() => _TenantInvoiceDialogState();
}

class _TenantInvoiceDialogState extends State<TenantInvoiceDialog> {
  final _boundary = GlobalKey();
  bool _busy = false;
  late bool _bankTransfer = widget.initialBankTransfer;
  bool _pickingReceipt = false;
  String? _receiptError;

  String get _period =>
      'Tháng ${widget.invoice.periodMonth.month}/${widget.invoice.periodMonth.year}';

  void _toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  void _print() {
    final html = buildInvoiceHtmlFromParts(
      invoice: portalInvoiceToView(widget.invoice, widget.roomCode),
      propertyName: widget.propertyName,
      propertyAddress: widget.propertyAddress,
      tenantNames: widget.tenantNames,
      payment: widget.payment,
    );
    if (!printInvoiceHtml(html)) {
      _toast(
          'Không thể mở tab in hóa đơn — trình duyệt có thể đang chặn pop-up.');
    }
  }

  Future<void> _copy(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) _toast('Đã sao chép.');
    } catch (_) {
      if (mounted) {
        _toast('Chưa sao chép được. Hãy nhấn giữ nội dung để sao chép.');
      }
    }
  }

  void _downloadQr() {
    final info = widget.payment;
    final bytes = info?.qrBytes;
    if (bytes == null) return;
    final mime = info!.qrImage!.split(';').first.replaceFirst('data:', '');
    final extension = switch (mime) {
      'image/jpeg' => 'jpg',
      'image/webp' => 'webp',
      _ => 'png',
    };
    try {
      if (!downloadBytes('qr-thanh-toan.$extension', bytes, mime)) {
        _toast(
            'Thiết bị này chưa hỗ trợ tải QR. Hãy dùng số tài khoản để chuyển khoản.');
      }
    } catch (_) {
      _toast('Chưa tải được QR. Hãy thử lại.');
    }
  }

  void _zoomQr(Uint8List bytes) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('QR chuyển khoản'),
          content: SizedBox(
            width: 320,
            height: 320,
            child: InteractiveViewer(
              child: ColoredBox(
                color: Colors.white,
                child: Image.memory(bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) =>
                        const Center(child: Text('Không hiển thị được mã QR'))),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: _downloadQr, child: const Text('Tải QR')),
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Đóng')),
          ],
        ),
      );

  Future<void> _uploadReceipt() async {
    if (_pickingReceipt) return;
    setState(() {
      _pickingReceipt = true;
      _receiptError = null;
    });
    try {
      final image = await pickInvoiceReceiptImage();
      if (!mounted || image == null) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InvoiceReceiptsDialog(
          invoiceId: widget.invoice.id,
          remaining: widget.invoice.remaining,
          initialImage: image,
        ),
      );
    } on TenantRequestValidationException catch (error) {
      if (mounted) setState(() => _receiptError = error.message);
    } catch (_) {
      if (mounted) {
        setState(
            () => _receiptError = 'Không đọc được ảnh biên lai. Hãy chọn lại.');
      }
    } finally {
      if (mounted) setState(() => _pickingReceipt = false);
    }
  }

  Future<void> _downloadImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary = _boundary.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('not ready');
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('encode failed');
      final bytes = Uint8List.view(data.buffer);
      final name =
          'hoa-don-${widget.roomCode}-${widget.invoice.periodMonth.year}-${widget.invoice.periodMonth.month.toString().padLeft(2, '0')}.png'
              .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      if (!downloadBytes(name, bytes, 'image/png')) {
        _toast('Thiết bị này chưa hỗ trợ tải ảnh. Hãy dùng nút In / Lưu PDF.');
      }
    } catch (_) {
      _toast('Chưa tạo được ảnh hóa đơn. Hãy thử lại hoặc dùng In / Lưu PDF.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final info = widget.payment;
    final qr = info?.qrBytes;
    final content =
        info?.transferContent(roomCode: widget.roomCode, period: _period);
    final payable = inv.canPay;
    final compact = MediaQuery.sizeOf(context).width < 600;
    const ink = Colors.black87;
    Widget line(String a, String b, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                    child: Text(a,
                        style: TextStyle(
                            color: ink,
                            fontWeight: bold ? FontWeight.bold : null))),
                const SizedBox(width: 12),
                Text(b,
                    style: TextStyle(
                        color: ink, fontWeight: bold ? FontWeight.bold : null)),
              ]),
        );
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: RepaintBoundary(
            key: _boundary,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: ink),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                          child: Text(widget.propertyName,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold))),
                      if (widget.propertyAddress != null)
                        Center(child: Text(widget.propertyAddress!)),
                      const SizedBox(height: 8),
                      Center(
                          child: Text(
                              'HÓA ĐƠN · Phòng ${widget.roomCode} · $_period',
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w600))),
                      const SizedBox(height: 10),
                      if (widget.tenantNames != null)
                        Text('Người thuê: ${widget.tenantNames}'),
                      Text(
                          'Trạng thái: ${inv.paymentTimingLabel(DateTime.now())}'),
                      if (inv.status.dbValue == 'partially_paid')
                        const Text('Đã thanh toán một phần'),
                      Text('Ngày phát hành: ${fmtDate(inv.issueDate)}'),
                      Text('Hạn thanh toán: ${fmtDate(inv.dueDate)}'),
                      const Divider(height: 20),
                      for (final item in inv.items)
                        line(item.description, formatCurrency(item.amount)),
                      const Divider(height: 20),
                      line('Tổng cộng', formatCurrency(inv.total), bold: true),
                      line('Đã thanh toán', formatCurrency(inv.paidAmount)),
                      line('Còn lại', formatCurrency(inv.remaining),
                          bold: true),
                      if (inv.previousBalance > 0)
                        Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                                'Dư nợ kỳ trước (tham khảo, thu ở hóa đơn gốc): ${formatCurrency(inv.previousBalance)}',
                                style: const TextStyle(fontSize: 12))),
                      if (widget.occupantCount > 1 && inv.remaining > 0)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                                'Chia đều ${widget.occupantCount} người ở: ${formatCurrency(equalShare(inv.remaining, widget.occupantCount))}/người (tham khảo, chủ trọ vẫn thu theo hóa đơn của phòng).',
                                style: const TextStyle(fontSize: 12))),
                      if (payable) ...[
                        const Divider(height: 24),
                        if (inv.timing(DateTime.now()) ==
                            TenantInvoiceTiming.upcoming) ...[
                          const Text(
                              'Thanh toán sớm là tùy chọn. Khoản tiền này được ghi nhận cho đúng kỳ hóa đơn sau khi chủ trọ xác nhận.'),
                          const SizedBox(height: 12),
                        ],
                        const Text('Phương thức thanh toán',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          ChoiceChip(
                              label: const Text('Chuyển khoản'),
                              selected: _bankTransfer,
                              onSelected: (_) =>
                                  setState(() => _bankTransfer = true)),
                          ChoiceChip(
                              label: const Text('Tiền mặt'),
                              selected: !_bankTransfer,
                              onSelected: (_) =>
                                  setState(() => _bankTransfer = false)),
                        ]),
                        if (!_bankTransfer) ...[
                          const SizedBox(height: 8),
                          const Text(
                              'Thanh toán trực tiếp cho chủ trọ và yêu cầu xác nhận đã nhận tiền. Hóa đơn cập nhật sau khi chủ trọ ghi nhận.'),
                        ],
                      ],
                      if (payable &&
                          _bankTransfer &&
                          info != null &&
                          !info.isEmpty) ...[
                        const Divider(height: 24),
                        const Text('Thông tin số tài khoản',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        line(
                            'Số tiền cần chuyển', formatCurrency(inv.remaining),
                            bold: true),
                        if (inv.remaining > 0) ...[
                          const Text(
                              '1. Quét QR bằng ứng dụng ngân hàng hoặc sao chép thông tin bên dưới.'),
                          const Text(
                              '2. Kiểm tra tên người nhận và số tiền cần chuyển. QR có thể chưa điền sẵn số tiền.'),
                          const Text(
                              '3. Chuyển thành công rồi tải biên lai để chủ trọ xác nhận.'),
                          const SizedBox(height: 10),
                        ],
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (info.bankName != null)
                                Text('Ngân hàng: ${info.bankName}'),
                              if (info.accountNumber != null)
                                SelectableText(
                                    'Số tài khoản: ${info.accountNumber}'),
                              if (info.accountHolder != null)
                                Text('Chủ tài khoản: ${info.accountHolder}'),
                              if (content != null)
                                SelectableText(
                                    'Nội dung chuyển khoản: $content'),
                              Wrap(spacing: 8, runSpacing: 4, children: [
                                if (info.accountNumber != null)
                                  TextButton.icon(
                                    onPressed: () => _copy(info.accountNumber!),
                                    icon: const Icon(AppIcons.copyAll),
                                    label: const Text('Sao chép số tài khoản'),
                                  ),
                                if (content != null)
                                  TextButton.icon(
                                    onPressed: () => _copy(content),
                                    icon: const Icon(AppIcons.copyAll),
                                    label: const Text('Sao chép nội dung'),
                                  ),
                              ]),
                              if (qr != null) ...[
                                const SizedBox(height: 10),
                                Center(
                                  child: Column(children: [
                                    Image.memory(qr,
                                        width: 220,
                                        height: 220,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) =>
                                            const SizedBox(
                                                width: 160,
                                                height: 160,
                                                child: Center(
                                                    child: Text(
                                                        'Không hiển thị được mã QR',
                                                        textAlign: TextAlign
                                                            .center)))),
                                    const Text('Quét mã để thanh toán',
                                        style: TextStyle(fontSize: 11)),
                                    Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 8,
                                        children: [
                                          TextButton.icon(
                                            onPressed: () => _zoomQr(qr),
                                            icon: const Icon(AppIcons.zoomIn),
                                            label: const Text('Phóng to QR'),
                                          ),
                                          TextButton.icon(
                                            onPressed: _downloadQr,
                                            icon: const Icon(AppIcons.download),
                                            label: const Text('Tải QR'),
                                          ),
                                        ]),
                                    const Text(
                                        'Dùng cùng điện thoại? Tải QR rồi chọn ảnh trong ứng dụng ngân hàng.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 12)),
                                  ]),
                                ),
                              ],
                            ]),
                      ],
                      if (payable &&
                          _bankTransfer &&
                          (info == null || info.isEmpty)) ...[
                        const Divider(height: 24),
                        const Text(
                            'Chủ trọ chưa cung cấp thông tin chuyển khoản. Hãy liên hệ chủ trọ trước khi thanh toán.'),
                      ],
                      if (widget.showReceipts && payable && _bankTransfer) ...[
                        const SizedBox(height: 12),
                        const Text(
                            'Minh chứng gửi lên sẽ chờ chủ trọ xác nhận. Số tiền đã thanh toán chỉ cập nhật sau khi đối soát.'),
                      ],
                    ]),
              ),
            ),
          ),
        ),
      ),
      actions: [
        if (compact)
          SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_receiptError case final String error)
                    Text(error,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  if (widget.showReceipts && payable && _bankTransfer)
                    FilledButton.icon(
                        onPressed: _pickingReceipt ? null : _uploadReceipt,
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Tải ảnh biên lai lên')),
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PopupMenuButton<String>(
                          tooltip: 'Tùy chọn hóa đơn',
                          onSelected: (value) {
                            switch (value) {
                              case 'print':
                                _print();
                                break;
                              case 'image':
                                _downloadImage();
                                break;
                              case 'history':
                                showDialog<void>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (_) => InvoiceReceiptsDialog(
                                        invoiceId: inv.id,
                                        remaining: inv.remaining));
                                break;
                            }
                          },
                          itemBuilder: (_) => [
                            if (widget.showReceipts)
                              const PopupMenuItem(
                                  value: 'history',
                                  child: Text('Lịch sử biên lai')),
                            const PopupMenuItem(
                                value: 'print', child: Text('In / Lưu PDF')),
                            if (!_busy)
                              const PopupMenuItem(
                                  value: 'image',
                                  child: Text('Tải ảnh hóa đơn về')),
                          ],
                          child: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 12),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.more_horiz),
                                    SizedBox(width: 6),
                                    Text('Tùy chọn'),
                                  ])),
                        ),
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Đóng')),
                      ]),
                ],
              ))
        else ...[
          if (_receiptError case final String error)
            Text(error,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (widget.showReceipts && payable && _bankTransfer)
            FilledButton.icon(
              onPressed: _pickingReceipt ? null : _uploadReceipt,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Tải ảnh biên lai lên'),
            ),
          if (widget.showReceipts)
            OutlinedButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => InvoiceReceiptsDialog(
                  invoiceId: widget.invoice.id,
                  remaining: widget.invoice.remaining,
                ),
              ),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Lịch sử biên lai'),
            ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng')),
          OutlinedButton.icon(
              onPressed: _print,
              icon: const Icon(AppIcons.print),
              label: const Text('In / Lưu PDF')),
          FilledButton.icon(
              onPressed: _busy ? null : _downloadImage,
              icon: const Icon(AppIcons.download),
              label: Text(_busy ? 'Đang tạo ảnh…' : 'Tải ảnh hóa đơn về')),
        ],
      ],
    );
  }
}
