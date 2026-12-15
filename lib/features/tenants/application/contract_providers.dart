import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/supabase_provider.dart';
import '../../properties/application/property_providers.dart';
import '../data/contract_repository.dart';
import '../domain/contract.dart';

final contractRepositoryProvider = Provider<ContractRepository>((ref) {
  return ContractRepository(ref.watch(supabaseClientProvider));
});

/// Danh sách hợp đồng (kèm mã phòng + tên người thuê) của nhà trọ
/// đang chọn. Rỗng nếu chưa có nhà trọ. Sau khi tạo/kết thúc hợp đồng,
/// gọi `ref.invalidate(contractsProvider)` (và thường cả
/// `roomsProvider` vì trạng thái phòng có thể đã đổi theo trigger).
final contractsProvider = FutureProvider<List<ContractView>>((ref) async {
  final property = ref.watch(currentPropertyProvider);
  if (property == null) return [];
  return ref.watch(contractRepositoryProvider).fetchContracts(property.id);
});
