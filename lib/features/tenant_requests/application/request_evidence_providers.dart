import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../rooms/data/picked_image.dart';
import '../data/evidence_picker.dart';
import '../data/tenant_request_portal_repository.dart';
import '../domain/request_evidence.dart';
import 'tenant_requests_providers.dart';

typedef RequestEvidencePicker = Future<List<PickedImage>> Function({
  required bool camera,
  required int remaining,
});
final requestEvidencePickerProvider = Provider<RequestEvidencePicker>(
  (ref) => pickRequestEvidence,
);
final tenantRequestPortalRepositoryProvider =
    Provider<TenantRequestPortalRepository>(
  (ref) => TenantRequestPortalRepository(ref.watch(supabaseClientProvider)),
);

class PortalRequestQuery {
  const PortalRequestQuery(this.identity, this.page);
  final PortalRequestIdentity identity;
  final int page;
  @override
  bool operator ==(Object other) =>
      other is PortalRequestQuery &&
      identity == other.identity &&
      page == other.page;
  @override
  int get hashCode => Object.hash(identity, page);
}

final portalRequestHistoryProvider = FutureProvider.autoDispose
    .family<PortalRequestHistory, PortalRequestQuery>((ref, query) async {
  final timer = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  return ref
      .watch(tenantRequestPortalRepositoryProvider)
      .history(query.identity, page: query.page);
});

class EvidenceGalleryKey {
  EvidenceGalleryKey(List<String> paths, {this.identity})
      : paths = List.unmodifiable(paths);
  final List<String> paths;
  final PortalRequestIdentity? identity;
  @override
  bool operator ==(Object other) =>
      other is EvidenceGalleryKey &&
      identity == other.identity &&
      listEquals(paths, other.paths);
  @override
  int get hashCode => Object.hash(identity, Object.hashAll(paths));
}

final requestEvidenceUrlsProvider = FutureProvider.autoDispose
    .family<Map<String, String>, EvidenceGalleryKey>((ref, key) async {
  // Tenant URLs expire after ten minutes; renew before expiry while visible.
  final timer = Timer(
    Duration(minutes: key.identity == null ? 50 : 8),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  ref.onCancel(timer.cancel);
  ref.onResume(ref.invalidateSelf);
  if (key.identity != null) {
    return ref
        .watch(tenantRequestPortalRepositoryProvider)
        .photoUrls(key.identity!, key.paths);
  }
  final repository = ref.watch(tenantRequestsRepositoryProvider);
  final results = await Future.wait(
    key.paths.map((path) async {
      try {
        return MapEntry(path, await repository.signedPhotoUrl(path));
      } catch (_) {
        return null;
      }
    }),
  );
  final urls = Map.fromEntries(
    results.whereType<MapEntry<String, String>>(),
  );
  if (urls.isEmpty && key.paths.isNotEmpty) {
    throw const TenantRequestValidationException(
      'Không tải được ảnh minh chứng.',
    );
  }
  return urls;
});
