import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/supabase_provider.dart';
import '../data/tenant_account_repository.dart';

final tenantAccountRepositoryProvider = Provider<TenantAccountRepository>(
    (ref) => TenantAccountRepository(ref.watch(supabaseClientProvider)));
