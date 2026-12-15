import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/tenant_residence.dart';

ContractView contract(
        String room, ContractStatus status, List<ContractTenantInfo> tenants) =>
    ContractView(
        id: room,
        roomId: room,
        roomCode: room,
        startDate: DateTime(2026),
        monthlyRent: 1,
        depositAmount: 0,
        depositStatus: DepositStatus.held,
        status: status,
        tenants: tenants);

ContractTenantInfo person(String id, {bool movedOut = false}) =>
    ContractTenantInfo(
        tenantId: id,
        fullName: id,
        isRepresentative: false,
        movedOut: movedOut);

void main() {
  test('living, left and never-contracted tenants are told apart', () {
    final r = tenantResidence([
      contract('P1', ContractStatus.active,
          [person('a'), person('b', movedOut: true)]),
      contract('P2', ContractStatus.ended, [person('c')]),
      contract('P3', ContractStatus.active, [person('a')]),
    ]);
    expect(r.isLiving('a'), isTrue);
    expect(r.labelFor('a'), 'Đang ở: P1, P3');
    expect(r.isLiving('b'), isFalse);
    expect(r.labelFor('b'), 'Đã rời');
    expect(r.labelFor('c'), 'Đã rời');
    expect(r.labelFor('d'), 'Chưa có hợp đồng');
  });
  test('unknown contract list never claims anyone is living', () {
    expect(tenantResidence(null).isLiving('a'), isFalse);
  });
  test('parser reads moved_out_at', () {
    final t = ContractTenantInfo.fromJson({
      'tenant_id': 'x',
      'moved_out_at': '2026-11-30',
      'tenants': {'full_name': 'X'}
    });
    expect(t.movedOut, isTrue);
  });
}
