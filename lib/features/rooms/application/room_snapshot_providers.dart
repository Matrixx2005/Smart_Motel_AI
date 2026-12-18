import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../billing/application/billing_providers.dart';
import '../../tenant_requests/application/tenant_requests_providers.dart';
import '../../tenant_requests/domain/tenant_request.dart';
import '../../tenants/application/contract_providers.dart';
import '../domain/room_snapshot.dart';
import 'room_providers.dart';

/// Tình trạng thuê và thu tiền của một phòng trong nhà trọ đang chọn.
/// `data(null)` nghĩa là phòng không còn tồn tại.
final roomSnapshotProvider = Provider.autoDispose
    .family<AsyncValue<RoomSnapshot?>, String>((ref, roomId) {
  final now = DateTime.now();
  final rooms = ref.watch(roomsProvider);
  final contracts = ref.watch(contractsProvider);
  final outstanding = ref.watch(outstandingInvoicesProvider);
  final period = ref.watch(invoicesForPeriodProvider(normalizePeriod(now)));
  for (final value in <AsyncValue<Object?>>[
    rooms,
    contracts,
    outstanding,
    period
  ]) {
    if (value.hasError && !value.hasValue) {
      return AsyncValue.error(value.error!, value.stackTrace!);
    }
  }
  if (!rooms.hasValue ||
      !contracts.hasValue ||
      !outstanding.hasValue ||
      !period.hasValue) {
    return const AsyncValue.loading();
  }
  final room = rooms.value!.where((r) => r.id == roomId).firstOrNull;
  if (room == null) return const AsyncValue.data(null);
  return AsyncValue.data(RoomSnapshot.build(
    room: room,
    contracts: contracts.value!,
    outstanding: outstanding.value!,
    currentPeriod: period.value!,
    now: now,
  ));
});

/// Yêu cầu hỗ trợ của một phòng: chưa xử lý trước, rồi mới nhất trước.
final roomRequestsProvider = FutureProvider.autoDispose
    .family<List<TenantRequest>, ({String propertyId, String roomCode})>(
        (ref, key) async {
  final page = await ref.watch(tenantRequestsRepositoryProvider).fetchRequests(
        key.propertyId,
        query: TenantRequestQuery(search: key.roomCode, page: 0),
      );
  // Tìm kiếm khớp theo chuỗi con (VIP1 cũng khớp VIP10), nên lọc lại chính xác.
  final items = page.items.where((r) => r.roomCode == key.roomCode).toList()
    ..sort((a, b) {
      final open = (a.status == TenantRequestStatus.resolved ? 1 : 0) -
          (b.status == TenantRequestStatus.resolved ? 1 : 0);
      return open != 0 ? open : b.createdAt.compareTo(a.createdAt);
    });
  return items;
});
