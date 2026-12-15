import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/tenant_repository.dart';
import '../domain/tenant.dart';
import '../../auth/application/auth_providers.dart';
import '../../properties/application/property_providers.dart';

final tenantRepositoryProvider = Provider<TenantRepository>((ref) {
  return TenantRepository(ref.watch(supabaseClientProvider));
});

/// Registry for the selected property and current management session.
/// Never reuse a previous account's list or another property's profiles.
final tenantsProvider = FutureProvider.autoDispose<List<Tenant>>((ref) async {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  final property = ref.watch(currentPropertyProvider);
  if (userId == null || property == null) return [];
  return ref.watch(tenantRepositoryProvider).fetchTenants(property.id);
});
