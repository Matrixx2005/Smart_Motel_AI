import 'contract.dart';

/// Tổng hợp tình trạng cư trú của từng người thuê từ danh sách hợp đồng.
TenantResidence tenantResidence(List<ContractView>? contracts) {
  final living = <String, Set<String>>{};
  final everInContract = <String>{};
  for (final contract in contracts ?? const <ContractView>[]) {
    for (final tenant in contract.tenants) {
      everInContract.add(tenant.tenantId);
      if (contract.status == ContractStatus.active && !tenant.movedOut) {
        living.putIfAbsent(tenant.tenantId, () => {}).add(contract.roomCode);
      }
    }
  }
  return TenantResidence._(living, everInContract);
}

class TenantResidence {
  const TenantResidence._(this._living, this._everInContract);
  final Map<String, Set<String>> _living;
  final Set<String> _everInContract;

  bool isLiving(String tenantId) => _living.containsKey(tenantId);

  String labelFor(String tenantId) {
    final rooms = _living[tenantId];
    if (rooms != null) return 'Đang ở: ${(rooms.toList()..sort()).join(', ')}';
    return _everInContract.contains(tenantId) ? 'Đã rời' : 'Chưa có hợp đồng';
  }
}
