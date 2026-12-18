import '../../billing/domain/invoice.dart';
import '../../tenants/domain/contract.dart';
import 'room.dart';

/// Tình trạng thu tiền của một phòng, theo thứ tự ưu tiên hiển thị.
enum RoomPaymentState {
  overdue('Quá hạn thanh toán'),
  unpaid('Chưa thanh toán'),
  paid('Đã thanh toán'),
  notBilled('Chưa lập hóa đơn tháng này'),
  noContract('Chưa có người thuê');

  const RoomPaymentState(this.label);
  final String label;
}

/// Gộp phòng + hợp đồng đang hiệu lực + hóa đơn còn nợ thành những gì chủ
/// trọ cần thấy nhanh khi chọn một phòng. Không truy vấn gì thêm: dùng lại
/// dữ liệu của `contractsProvider`, `outstandingInvoicesProvider` và hóa đơn
/// kỳ hiện tại.
class RoomSnapshot {
  const RoomSnapshot({
    required this.room,
    required this.contract,
    required this.occupants,
    required this.unpaid,
    required this.currentInvoice,
    required this.state,
  });

  final Room room;
  final ContractView? contract;

  /// Người còn ở trong hợp đồng (chưa chuyển đi, hồ sơ chưa bị xóa).
  final List<ContractTenantInfo> occupants;

  /// Hóa đơn còn nợ của phòng, hạn sớm nhất trước.
  final List<InvoiceView> unpaid;

  /// Hóa đơn kỳ hiện tại của hợp đồng đang hiệu lực, nếu đã lập.
  final InvoiceView? currentInvoice;
  final RoomPaymentState state;

  int get unpaidTotal => unpaid.fold(0, (sum, i) => sum + i.remaining);

  /// Tiền thuê theo hợp đồng nếu có, nếu không là giá niêm yết của phòng.
  int get monthlyRent => contract?.monthlyRent ?? room.baseRent;

  ContractTenantInfo? get representative =>
      occupants.where((t) => t.isRepresentative).firstOrNull ??
      occupants.firstOrNull;

  static bool isOverdue(InvoiceView invoice, DateTime now) {
    if (invoice.status == InvoiceStatus.overdue) return true;
    final due = invoice.dueDate;
    return due != null &&
        DateTime(due.year, due.month, due.day)
            .isBefore(DateTime(now.year, now.month, now.day));
  }

  factory RoomSnapshot.build({
    required Room room,
    required List<ContractView> contracts,
    required List<InvoiceView> outstanding,
    required List<InvoiceView> currentPeriod,
    required DateTime now,
  }) {
    final active = contracts
        .where((c) => c.roomId == room.id && c.status == ContractStatus.active)
        .toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    final contract = active.firstOrNull;
    final occupants = contract == null
        ? const <ContractTenantInfo>[]
        : contract.tenants.where((t) => !t.movedOut && !t.deleted).toList();
    final unpaid = outstanding
        .where((i) => i.roomId == room.id && i.remaining > 0)
        .toList()
      ..sort((a, b) =>
          (a.dueDate ?? a.periodMonth).compareTo(b.dueDate ?? b.periodMonth));
    final current = contract == null
        ? null
        : currentPeriod
            .where((i) =>
                i.contractId == contract.id &&
                i.status != InvoiceStatus.draft &&
                i.status != InvoiceStatus.void_)
            .firstOrNull;
    final RoomPaymentState state;
    if (unpaid.any((i) => isOverdue(i, now))) {
      state = RoomPaymentState.overdue;
    } else if (unpaid.isNotEmpty) {
      state = RoomPaymentState.unpaid;
    } else if (contract == null) {
      state = RoomPaymentState.noContract;
    } else if (current == null) {
      state = RoomPaymentState.notBilled;
    } else {
      state = RoomPaymentState.paid;
    }
    return RoomSnapshot(
      room: room,
      contract: contract,
      occupants: occupants,
      unpaid: unpaid,
      currentInvoice: current,
      state: state,
    );
  }
}
