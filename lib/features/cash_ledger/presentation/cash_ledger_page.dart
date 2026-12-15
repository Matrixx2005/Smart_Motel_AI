import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import '../../../core/utils/user_error.dart';
import '../../../shared/widgets/workspace_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/stat_card.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../properties/application/property_providers.dart';
import '../application/cash_ledger_providers.dart';
import '../domain/cash_flow_forecast.dart';
import '../domain/cash_ledger_entry.dart';

String _periodLabel(DateTime period) => 'Tháng ${period.month}/${period.year}';

AppSemanticColor _entryColor(CashLedgerEntry entry) =>
    entry.isInflow ? AppSemanticColor.success : AppSemanticColor.danger;

/// Trang "Sổ quỹ" — ghi lại THỰC TẾ tiền vào/ra theo từng ngày (gộp
/// `payments` + `expenses`, xem `CashLedgerRepository`), cùng một dự
/// báo dòng tiền đơn giản cho 3 tháng tới. Khác với trang "Báo cáo"
/// (chỉ có tổng doanh thu/chi phí theo tháng), trang này cho thấy
/// TỪNG khoản thu/chi theo thời gian — giống một cuốn sổ quỹ thật.
///
/// Chỉ xem, không có hành động thêm/sửa/xóa ở đây — muốn ghi nhận
/// thanh toán thì vào "Điện nước & Hóa đơn", muốn ghi chi phí thì vào
/// "Chi phí"; trang này chỉ GỘP LẠI để xem cho tiện, tránh trùng công
/// việc với 2 trang đó.
class CashLedgerPage extends ConsumerStatefulWidget {
  const CashLedgerPage({super.key});

  @override
  ConsumerState<CashLedgerPage> createState() => _CashLedgerPageState();
}

class _CashLedgerPageState extends ConsumerState<CashLedgerPage> {
  late DateTime _period =
      DateTime(DateTime.now().year, DateTime.now().month, 1);

  void _changeMonth(int delta) {
    setState(() {
      _period = DateTime(_period.year, _period.month + delta, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final property = ref.watch(currentPropertyProvider);

    if (property == null) {
      return Scaffold(
        appBar: const WorkspaceAppBar(title: Text('Sổ quỹ')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bạn cần tạo nhà trọ trước khi xem sổ quỹ.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go('/dashboard'),
                  child: const Text('Về trang tổng quan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final ledgerAsync = ref.watch(cashLedgerProvider(_period));
    final forecastAsync = ref.watch(cashFlowForecastProvider);

    return Scaffold(
      appBar: const WorkspaceAppBar(title: Text('Sổ quỹ')),
      body: Column(
        children: [
          Material(
            color: context.colors.neutralBg,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(AppIcons.chevronLeft),
                    onPressed: () => _changeMonth(-1),
                  ),
                  SizedBox(
                    width: 140,
                    child: Text(
                      _periodLabel(_period),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(AppIcons.chevronRight),
                    onPressed: () => _changeMonth(1),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ledgerAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(userErrorMessage(error)),
                    ),
                    data: (entries) =>
                        _LedgerSection(period: _period, entries: entries),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'Dự báo dòng tiền 3 tháng tới',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ước tính đơn giản: thu = tiền thuê của các hợp đồng đang hiệu lực, '
                    'chi = trung bình chi phí thực tế 3 tháng gần nhất. Không tính điện '
                    'nước vì mỗi tháng khác nhau.',
                    style: TextStyle(color: context.colors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  forecastAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => Text(userErrorMessage(error)),
                    data: (points) => _ForecastTable(points: points),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerSection extends StatelessWidget {
  const _LedgerSection({required this.period, required this.entries});

  final DateTime period;
  final List<CashLedgerEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return EmptyState(
        icon: AppIcons.accountBalance,
        title:
            'Chưa có khoản thu/chi nào trong ${_periodLabel(period).toLowerCase()}',
        message:
            'Sổ quỹ sẽ tự gộp các khoản thu tiền hóa đơn/cọc (từ trang Hóa đơn, '
            'Người thuê) và chi phí (từ trang Chi phí) ngay khi có dữ liệu.',
      );
    }

    final totalIn = entries
        .where((e) => e.isInflow)
        .fold<int>(0, (sum, e) => sum + e.amount);
    final totalOut = entries
        .where((e) => !e.isInflow)
        .fold<int>(0, (sum, e) => sum + -e.amount);
    final balance = totalIn - totalOut;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 220,
              child: StatCard(
                title: 'Tổng thu',
                value: formatCurrency(totalIn),
                icon: AppIcons.arrowCircleDown,
                color: context.colors.success,
              ),
            ),
            SizedBox(
              width: 220,
              child: StatCard(
                title: 'Tổng chi',
                value: formatCurrency(totalOut),
                icon: AppIcons.arrowCircleUp,
                color: context.colors.danger,
              ),
            ),
            SizedBox(
              width: 220,
              child: StatCard(
                title: 'Số dư trong tháng',
                value: formatCurrency(balance),
                icon: AppIcons.accountBalanceWallet,
                color: balance >= 0
                    ? context.colors.primary
                    : context.colors.warning,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Ngày')),
              DataColumn(label: Text('Loại')),
              DataColumn(label: Text('Nội dung')),
              DataColumn(label: Text('Số tiền')),
            ],
            rows: entries.map((entry) {
              final d = entry.date;
              final dateLabel =
                  '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
              return DataRow(
                cells: [
                  DataCell(Text(dateLabel)),
                  DataCell(StatusChip(
                      label: entry.type.label, color: _entryColor(entry))),
                  DataCell(Text(entry.description)),
                  DataCell(
                    Text(
                      '${entry.isInflow ? '+' : '-'}${formatCurrency(entry.amount.abs())}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _entryColor(entry).resolve(context).foreground,
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _ForecastTable extends StatelessWidget {
  const _ForecastTable({required this.points});

  final List<CashFlowForecastPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Tháng')),
          DataColumn(label: Text('Dự kiến thu')),
          DataColumn(label: Text('Dự kiến chi')),
          DataColumn(label: Text('Dự kiến lợi nhuận')),
        ],
        rows: points.map((p) {
          return DataRow(
            cells: [
              DataCell(Text(_periodLabel(p.month))),
              DataCell(Text(formatCurrency(p.expectedRevenue))),
              DataCell(Text(formatCurrency(p.expectedExpense))),
              DataCell(
                Text(
                  formatCurrency(p.expectedProfit),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: p.expectedProfit >= 0
                        ? AppSemanticColor.success.resolve(context).foreground
                        : AppSemanticColor.danger.resolve(context).foreground,
                  ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}
