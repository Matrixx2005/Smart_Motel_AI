import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/tenant_requests_repository.dart';
import '../domain/tenant_request.dart';

final tenantRequestsRepositoryProvider = Provider<TenantRequestsRepository>(
  (ref) => TenantRequestsRepository(ref.watch(supabaseClientProvider)),
);
final tenantRequestQueryProvider =
    StateProvider.autoDispose.family<TenantRequestQuery, String>(
  (ref, id) => const TenantRequestQuery(),
);

final tenantRequestsProvider = FutureProvider.autoDispose
    .family<TenantRequestPage, String>((ref, propertyId) async {
  final query = ref.watch(tenantRequestQueryProvider(propertyId));
  final timer = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref
      .watch(tenantRequestsRepositoryProvider)
      .fetchRequests(propertyId, query: query);
});
final tenantRequestCountsProvider = FutureProvider.autoDispose
    .family<TenantRequestCounts, String>((ref, propertyId) async {
  final timer = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref.watch(tenantRequestsRepositoryProvider).fetchCounts(propertyId);
});
final newTenantRequestCountProvider = Provider.autoDispose<int?>((ref) {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return null;
  return ref
      .watch(tenantRequestCountsProvider(property.id))
      .valueOrNull
      ?.newCount;
});

void refreshTenantRequests(WidgetRef ref, String propertyId) {
  ref.invalidate(tenantRequestsProvider(propertyId));
  ref.invalidate(tenantRequestCountsProvider(propertyId));
}
