import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../application/contract_expiry_providers.dart';
import '../../application/contract_providers.dart';
import '../../domain/contract_expiry.dart';

class ContractExpiryNotice extends ConsumerWidget {
  const ContractExpiryNotice({super.key, this.onOpen});

  final VoidCallback? onOpen;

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
