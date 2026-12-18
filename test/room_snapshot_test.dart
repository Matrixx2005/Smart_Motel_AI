import 'package:flutter_test/flutter_test.dart';
import 'package:quan_li_nha_tro/features/billing/domain/invoice.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room.dart';
import 'package:quan_li_nha_tro/features/rooms/domain/room_snapshot.dart';
import 'package:quan_li_nha_tro/features/tenants/domain/contract.dart';

final now = DateTime(2026, 12, 18);
final room = Room(
    id: 'r1',
    propertyId: 'p',
    code: 'VIP1',
    baseRent: 1500000,
    status: RoomStatus.occupied,
    areaM2: 10,
    createdAt: DateTime(2026));

ContractView contract({ContractStatus status = ContractStatus.active}) =>
    ContractView(
      id: 'c1',
      roomId: 'r1',
      roomCode: 'VIP1',
      startDate: DateTime(2026, 1, 1),
      monthlyRent: 1600000,
      depositAmount: 1000000,
      depositStatus: DepositStatus.held,
      status: status,
      tenants: const [
        ContractTenantInfo(
            tenantId: 't1', fullName: 'Lan', isRepresentative: false),
        ContractTenantInfo(
            tenantId: 't2',
            fullName: 'Bình',
            phone: '0900',
            isRepresentative: true),
        ContractTenantInfo(
            tenantId: 't3',
            fullName: 'Đã chuyển đi',
            isRepresentative: false,
            movedOut: true),
      ],
    );

InvoiceView invoice(String id,
        {String roomId = 'r1',
        DateTime? due,
        int paid = 0,
        InvoiceStatus status = InvoiceStatus.issued,
        DateTime? period}) =>
    InvoiceView(
      id: id,
      contractId: 'c1',
      roomId: roomId,
      roomCode: 'VIP1',
      periodMonth: period ?? DateTime(2026, 12),
      dueDate: due,
      subtotal: 1600000,
      previousBalance: 0,
      total: 1600000,
      paidAmount: paid,
      status: status,
      items: const [],
    );

RoomSnapshot build(
        {List<ContractView>? contracts,
        List<InvoiceView> outstanding = const [],
        List<InvoiceView> period = const []}) =>
    RoomSnapshot.build(
        room: room,
        contracts: contracts ?? [contract()],
        outstanding: outstanding,
        currentPeriod: period,
        now: now);

void main() {
  test('counts current occupants and prefers the contract rent', () {
    final snapshot = build();
    expect(snapshot.occupants.map((t) => t.fullName), ['Lan', 'Bình']);
    expect(snapshot.representative?.fullName, 'Bình');
    expect(snapshot.monthlyRent, 1600000);
    expect(snapshot.state, RoomPaymentState.notBilled);
  });

  test('unpaid and overdue bills of this room only, earliest first', () {
    final snapshot = build(outstanding: [
      invoice('later', due: DateTime(2026, 12, 25), paid: 600000),
      invoice('other-room', roomId: 'r2', due: DateTime(2026, 1, 1)),
      invoice('earlier', due: DateTime(2026, 12, 20)),
    ]);
    expect(snapshot.unpaid.map((i) => i.id), ['earlier', 'later']);
    expect(snapshot.unpaidTotal, 1600000 + 1000000);
    expect(snapshot.state, RoomPaymentState.unpaid);

    final late = build(outstanding: [
      invoice('late', due: DateTime(2026, 12, 17)),
    ]);
    expect(late.state, RoomPaymentState.overdue);
    // Due today is not yet overdue.
    expect(build(outstanding: [invoice('today', due: now)]).state,
        RoomPaymentState.unpaid);
  });

  test('paid this month, and rooms without an active contract', () {
    expect(
        build(period: [
          invoice('dec', paid: 1600000, status: InvoiceStatus.paid)
        ]).state,
        RoomPaymentState.paid);
    expect(build(period: [invoice('draft', status: InvoiceStatus.draft)]).state,
        RoomPaymentState.notBilled);
    final empty = build(contracts: [contract(status: ContractStatus.ended)]);
    expect(empty.state, RoomPaymentState.noContract);
    expect(empty.occupants, isEmpty);
    expect(empty.monthlyRent, 1500000);
  });
}
