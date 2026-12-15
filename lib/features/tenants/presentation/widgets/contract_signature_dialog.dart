import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/db_error_translator.dart';
import '../../../../shared/widgets/signature_pad.dart';
import '../../application/contract_providers.dart';
import '../../domain/contract.dart';
import '../../../members/application/member_providers.dart';

final _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm');

/// Management users may sign only the landlord side; existing tenant
/// signatures remain visible. The database records signer and timestamp.
class ContractSignatureDialog extends ConsumerWidget {
  const ContractSignatureDialog({super.key, required this.contract});

  final ContractView contract;

  Future<void> _sign(BuildContext context, WidgetRef ref) async {
    final base64 = await SignaturePad.show(
      context,
      title: 'Bên cho thuê ký tên',
    );
    if (base64 == null) return;
    try {
      await ref.read(contractRepositoryProvider).signContract(
            contractId: contract.id,
            landlordSignature: base64,
          );
      ref.invalidate(contractsProvider);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(translateDbError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(canManageProvider);
    final contracts = ref.watch(contractsProvider).valueOrNull;
    final current = contracts?.firstWhere(
          (c) => c.id == contract.id,
          orElse: () => contract,
        ) ??
        contract;

    return AlertDialog(
      title: Text('Ký hợp đồng — phòng ${current.roomCode}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (current.signedAt != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Đã ký đủ hai bên lúc ${_dateTimeFormat.format(current.signedAt!)}',
                  style: TextStyle(
                      color: context.colors.success,
                      fontWeight: FontWeight.w600),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      const Text('Bên thuê',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      current.tenantSignature != null
                          ? SignatureThumbnail(
                              base64Png: current.tenantSignature!)
                          : const Text(
                              'Chưa có chữ ký. Không ký thay người thuê từ tài khoản quản lý.'),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: [
                      const Text('Bên cho thuê',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      current.landlordSignature != null
                          ? SignatureThumbnail(
                              base64Png: current.landlordSignature!)
                          : canManage
                              ? OutlinedButton(
                                  onPressed: () => _sign(context, ref),
                                  child: const Text('Ký bên cho thuê'),
                                )
                              : const Text('Chỉ chủ trọ hoặc quản lý được ký.'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        )),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
      ],
    );
  }
}
