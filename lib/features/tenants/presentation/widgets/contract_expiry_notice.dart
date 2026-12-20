import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../application/contract_expiry_providers.dart';
import '../../application/contract_providers.dart';
import '../../domain/contract.dart';
import '../../domain/contract_expiry.dart';
import '../../../members/application/member_providers.dart';
import 'renew_contract_dialog.dart';

class ContractExpiryNotice extends ConsumerWidget {
  const ContractExpiryNotice(
      {super.key, this.onOpen, this.listContracts = false});

  final VoidCallback? onOpen;

  /// Liệt kê từng hợp đồng (tối đa [_maxListed]) kèm nút gia hạn nhanh.
  final bool listContracts;
  static const _maxListed = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(contractTodayProvider);
    return ref.watch(contractsNeedingAttentionProvider).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  const Text('Không tải được nhắc hạn hợp đồng.'),
                  TextButton(
                    onPressed: () => ref.invalidate(contractsProvider),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          ),
          data: (contracts) {
            if (contracts.isEmpty) return const SizedBox.shrink();
            final overdue =
                contracts.where((c) => c.expiryOn(today)!.isOverdue).length;
            final dueSoon = contracts.length - overdue;
            final color = overdue > 0
                ? AppSemanticColor.danger
                : AppSemanticColor.warning;
            return Card(
              color: color.resolve(context).background,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(AppIcons.eventBusy,
                            color: color.resolve(context).foreground),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Hợp đồng sắp hết hạn',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$dueSoon hợp đồng đến hạn trong $contractExpiryWarningDays ngày tới'
                      ' • $overdue hợp đồng đã quá hạn.',
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Hợp đồng vẫn có hiệu lực cho đến khi bạn kết thúc.',
                    ),
                    if (listContracts) ...[
                      const SizedBox(height: 8),
                      for (final c in contracts.take(_maxListed))
                        _ExpiringContractRow(
                            contract: c,
                            expiry: c.expiryOn(today)!,
                            canRenew: ref.watch(canManageProvider)),
                      if (contracts.length > _maxListed)
                        Text(
                            'và ${contracts.length - _maxListed} hợp đồng khác.',
                            style: Theme.of(context).textTheme.bodySmall),
                    ],
                    if (onOpen != null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: onOpen,
                        icon: const Icon(AppIcons.people),
                        label: const Text('Mở Người thuê & hợp đồng'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
  }
}

class _ExpiringContractRow extends StatelessWidget {
  const _ExpiringContractRow(
      {required this.contract, required this.expiry, required this.canRenew});

  final ContractView contract;
  final ContractExpiry expiry;
  final bool canRenew;

  @override
  Widget build(BuildContext context) {
    final end = contract.endDate!;
    final names = contract.tenantNamesDisplay;
    return Padding(
      key: ValueKey('expiring-${contract.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Phòng ${contract.roomCode}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                    '$names · '
                    'hết hạn ${end.day}/${end.month}/${end.year} · ${expiry.label}',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (canRenew)
            TextButton(
              key: ValueKey('renew-${contract.id}'),
              onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => RenewContractDialog(contract: contract)),
              child: const Text('Gia hạn'),
            ),
        ],
      ),
    );
  }
}
