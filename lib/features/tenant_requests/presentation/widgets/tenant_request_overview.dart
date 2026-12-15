import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../properties/application/property_providers.dart';
import '../../application/tenant_requests_providers.dart';

class TenantRequestOverview extends ConsumerWidget {
  const TenantRequestOverview({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(currentPropertyProvider);
    if (property == null) return const SizedBox.shrink();
    final counts = ref.watch(tenantRequestCountsProvider(property.id));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Yêu cầu người thuê',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            counts.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                onPressed: () =>
                    ref.invalidate(tenantRequestCountsProvider(property.id)),
                child: const Text('Không tải được số yêu cầu. Thử lại'),
              ),
              data: (c) => Text(
                '${c.newCount} yêu cầu mới • ${c.inProgress} đang xử lý',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => context.go('/tenant-requests'),
              icon: const Icon(AppIcons.supportAgent),
              label: const Text('Xem và xử lý yêu cầu'),
            ),
          ],
        ),
      ),
    );
  }
}
