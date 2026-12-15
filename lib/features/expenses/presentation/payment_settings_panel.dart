import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/user_error.dart';
import '../../billing/application/payment_info_providers.dart';
import '../../properties/presentation/payment_info_dialog.dart';

class PaymentSettingsPanel extends ConsumerWidget {
  const PaymentSettingsPanel(
      {super.key,
      required this.propertyId,
      required this.propertyName,
      required this.canManage});
  final String propertyId;
  final String propertyName;
  final bool canManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Staff have no permission to read the management payment RPC.
    if (!canManage) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                  'Chỉ chủ trọ hoặc quản lý được cấu hình tài khoản nhận tiền.')));
    }
    final payment = ref.watch(paymentInfoProvider(propertyId));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Card(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tài khoản nhận tiền',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text('Nhà trọ: $propertyName'),
                    const SizedBox(height: 8),
                    const Text(
                        'Dùng chung cho tất cả hóa đơn của nhà trọ này. Người thuê chọn Chuyển khoản để xem số tài khoản và mã QR.'),
                    const Divider(height: 32),
                    payment.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(userErrorMessage(error,
                                fallback:
                                    'Chưa tải được tài khoản nhận tiền.')),
                            TextButton(
                                onPressed: () => ref.invalidate(
                                    paymentInfoProvider(propertyId)),
                                child: const Text('Tải lại')),
                          ]),
                      data: (info) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                info.isEmpty
                                    ? 'Chưa cấu hình tài khoản nhận tiền'
                                    : 'Đã lưu thông tin nhận tiền',
                                style: Theme.of(context).textTheme.titleMedium),
                            if (info.bankName != null)
                              Text('Ngân hàng: ${info.bankName}'),
                            if (info.accountNumber != null)
                              SelectableText(
                                  'Số tài khoản: ${info.accountNumber}'),
                            if (info.accountHolder != null)
                              Text('Chủ tài khoản: ${info.accountHolder}'),
                            const SizedBox(height: 12),
                            if (info.qrBytes case final bytes?)
                              Center(
                                  child: Image.memory(bytes,
                                      width: 180,
                                      height: 180,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Text(
                                          'Không đọc được ảnh QR. Hãy đổi ảnh khác.')))
                            else
                              const Text(
                                  'Chưa có mã QR. Thêm ảnh để người thuê quét khi chuyển khoản.'),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                                onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (_) => PaymentInfoDialog(
                                        propertyId: propertyId)),
                                icon: const Icon(Icons.qr_code_2),
                                label: Text(info.isEmpty
                                    ? 'Thêm tài khoản & tải QR'
                                    : 'Chỉnh sửa tài khoản / Đổi QR')),
                          ]),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                        'Dùng QR nhận tiền không đặt sẵn số tiền. Khi thay đổi tài khoản, thông tin mới sẽ áp dụng cho các hóa đơn được mở lại.'),
                  ]),
            )),
          )),
    );
  }
}
