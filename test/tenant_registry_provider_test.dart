import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:quan_li_nha_tro/features/auth/application/auth_providers.dart';
import 'package:quan_li_nha_tro/features/properties/application/property_providers.dart';
import 'package:quan_li_nha_tro/features/properties/domain/property.dart';
import 'package:quan_li_nha_tro/features/tenants/application/tenant_providers.dart';
import 'package:quan_li_nha_tro/features/tenants/data/tenant_repository.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/tenant.dart';

final userState = StateProvider<User?>((ref) => null);
final houseState = StateProvider<Property?>((ref) => null);

class RegistryFake extends TenantRepository {
  RegistryFake(super.client);
  final calls = <String>[];
  Completer<List<Tenant>>? pending;
  @override
  Future<List<Tenant>> fetchTenants(String propertyId,
      {bool unassigned = false}) async {
    calls.add(propertyId);
    if (pending != null) return pending!.future;
    return [
      Tenant.fromJson({
        'id': propertyId,
        'owner_id': 'owner',
        'full_name': propertyId,
        'created_at': '2026-01-01'
      })
    ];
  }
}

Property house(String id) => Property.fromJson({
      'id': id,
      'name': id,
      'owner_id': 'owner',
      'default_billing_day': 1,
      'default_due_day': 10,
      'currency': 'VND',
      'created_at': '2026-01-01'
    });
User user(String id) => User(
    id: id,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01');
void main() {
  test(
      'management registry resets on logout and rejects stale in-flight results after account change',
      () async {
    final client = SupabaseClient('https://example.invalid', 'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    final fake = RegistryFake(client);
    final container = ProviderContainer(overrides: [
      currentUserProvider.overrideWith((ref) => ref.watch(userState)),
      currentPropertyProvider.overrideWith((ref) => ref.watch(houseState)),
      tenantRepositoryProvider.overrideWithValue(fake),
    ]);
    final sub = container.listen(tenantsProvider, (_, __) {});
    addTearDown(() async {
      sub.close();
      container.dispose();
      await client.dispose();
    });
    container.read(userState.notifier).state = user('a');
    container.read(houseState.notifier).state = house('house-a');
    expect((await container.read(tenantsProvider.future)).single.id, 'house-a');
    fake.pending = Completer<List<Tenant>>();
    container.invalidate(tenantsProvider);
    container.read(tenantsProvider);
    await Future<void>.delayed(Duration.zero);
    final old = fake.pending!;
    fake.pending = null;
    container.read(userState.notifier).state = null;
    expect(await container.read(tenantsProvider.future), isEmpty);
    container.read(userState.notifier).state = user('b');
    container.read(houseState.notifier).state = house('house-b');
    expect((await container.read(tenantsProvider.future)).single.id, 'house-b');
    old.complete([
      Tenant.fromJson({
        'id': 'stale-a',
        'owner_id': 'a',
        'full_name': 'Old account',
        'created_at': '2026-01-01'
      })
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(tenantsProvider).requireValue.single.id, 'house-b');
    container.read(houseState.notifier).state = house('house-c');
    expect((await container.read(tenantsProvider.future)).single.id, 'house-c');
  });
}
