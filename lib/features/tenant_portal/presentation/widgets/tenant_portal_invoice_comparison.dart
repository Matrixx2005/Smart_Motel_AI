import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/tenant_portal_data.dart';

class TenantPortalInvoiceComparison extends StatefulWidget {
  const TenantPortalInvoiceComparison({super.key, required this.invoices});

  final List<TenantPortalInvoice> invoices;

  @override
  State<TenantPortalInvoiceComparison> createState() =>
      _TenantPortalInvoiceComparisonState();
}

class _TenantPortalInvoiceComparisonState
    extends State<TenantPortalInvoiceComparison> {
  String? _selectedPeriod;

  @override
  Widget build(BuildContext context) {
    final byPeriod = <String, TenantPortalInvoice>{};
    final published =
        widget.invoices
            .where(
              (invoice) => !{'draft', 'void'}.contains(invoice.status.dbValue),
            )
            .toList()
          ..sort((a, b) => b.periodMonth.compareTo(a.periodMonth));
    for (final invoice in published) {
      byPeriod.putIfAbsent(_periodKey(invoice.periodMonth), () => invoice);
    }
    if (byPeriod.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'So sánh hóa đơn với tháng trước',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Chưa có hóa đơn đã phát hành để hiển thị bảng so sánh.',
                style: TextStyle(color: context.colors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    final periodInvoices = byPeriod.entries.toList();
    final selectedKey = byPeriod.containsKey(_selectedPeriod)
        ? _selectedPeriod!
        : periodInvoices.first.key;
    final current = byPeriod[selectedKey]!;
    final previousMonth = DateTime(
      current.periodMonth.year,
      current.periodMonth.month - 1,
    );
    final previous = byPeriod[_periodKey(previousMonth)];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MonthlyCostChart(invoices: published),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 16),
            Text(
              'So sánh hóa đơn với tháng trước',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text(
              'Chênh lệch = kỳ đang xem trừ tháng trước; không cộng nợ cũ.',
            ),
            const SizedBox(height: 12),
            if (periodInvoices.length > 1)
              DropdownButtonFormField<String>(
                initialValue: selectedKey,
                decoration: const InputDecoration(labelText: 'Kỳ hóa đơn'),
                items: [
                  for (final entry in periodInvoices)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(_periodLabel(entry.value.periodMonth)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedPeriod = value);
                  }
                },
              )
            else
              Text('Kỳ đang xem: ${_periodLabel(current.periodMonth)}'),
            const SizedBox(height: 8),
            if (previous == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Chưa có hóa đơn của tháng ${previousMonth.month}/${previousMonth.year}; cột tháng trước và chênh lệch sẽ để trống.',
                  style: TextStyle(color: context.colors.textSecondary),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 20,
                columns: [
                  const DataColumn(label: Text('Khoản mục')),
                  DataColumn(
                    label: Text(
                      _periodLabel(previous?.periodMonth ?? previousMonth),
                    ),
                    numeric: true,
                  ),
                  DataColumn(
                    label: Text(_periodLabel(current.periodMonth)),
                    numeric: true,
                  ),
                  const DataColumn(label: Text('Chênh lệch'), numeric: true),
                ],
                rows: [
                  for (final row in _comparisonRows(current, previous))
                    DataRow(
                      cells: [
                        DataCell(Text(row.label)),
                        DataCell(
                          Text(
                            row.previous == null
                                ? '—'
                                : formatCurrency(row.previous!),
                          ),
                        ),
                        DataCell(Text(formatCurrency(row.current))),
                        DataCell(
                          Text(
                            row.difference == null
                                ? '—'
                                : _formatDifference(row.difference!),
                            style: TextStyle(
                              color: row.difference == null
                                  ? context.colors.textSecondary
                                  : row.difference! > 0
                                  ? context.colors.danger
                                  : row.difference! < 0
                                  ? context.colors.success
                                  : context.colors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  DataRow(
                    cells: [
                      const DataCell(
                        Text(
                          'Tổng hóa đơn',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      DataCell(
                        Text(
                          previous == null
                              ? '—'
                              : formatCurrency(previous.total),
                        ),
                      ),
                      DataCell(Text(formatCurrency(current.total))),
                      DataCell(
                        Text(
                          previous == null
                              ? '—'
                              : _formatDifference(
                                  current.total - previous.total,
                                ),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _MonthlyMetric { total, electricity, water, services }

/// Biểu đồ tự vẽ bằng các cột Flutter cơ bản, không cần thêm package.
/// Chỉ tính các khoản trong hóa đơn; nợ cũ không được cộng vào số liệu.
class _MonthlyCostChart extends StatefulWidget {
  const _MonthlyCostChart({required this.invoices});

  final List<TenantPortalInvoice> invoices;

  @override
  State<_MonthlyCostChart> createState() => _MonthlyCostChartState();
}

class _MonthlyCostChartState extends State<_MonthlyCostChart> {
  _MonthlyMetric _metric = _MonthlyMetric.total;

  @override
  Widget build(BuildContext context) {
    final months = widget.invoices.take(6).toList().reversed.toList();
    final values = [for (final invoice in months) _amountFor(invoice, _metric)];
    final maximum = values.fold<int>(
      0,
      (value, amount) => amount > value ? amount : value,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Biểu đồ chi phí theo tháng',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Chọn khoản muốn xem. Dữ liệu lấy từ hóa đơn đã phát hành, tối đa 6 tháng gần nhất.',
          style: TextStyle(color: context.colors.textSecondary),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final metric in _MonthlyMetric.values)
              ChoiceChip(
                label: Text(_metricLabel(metric)),
                selected: _metric == metric,
                onSelected: (_) => setState(() => _metric = metric),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (months.length < 2)
          Text(
            'Cần ít nhất 2 hóa đơn đã phát hành để so sánh giữa các tháng. Hóa đơn hiện có vẫn được hiển thị bên dưới.',
            style: TextStyle(color: context.colors.textSecondary),
          )
        else
          SizedBox(
            height: 124,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: constraints.maxWidth > months.length * 84
                      ? constraints.maxWidth
                      : months.length * 84.0,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var index = 0; index < months.length; index++)
                        Expanded(
                          child: _MonthlyBar(
                            label: _periodLabel(months[index].periodMonth),
                            amount: values[index],
                            maximum: maximum,
                            color: _metricColor(context, _metric),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (months.length >= 2 && maximum == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Chưa có khoản ${_metricLabel(_metric).toLowerCase()} trong các kỳ này.',
              style: TextStyle(color: context.colors.textSecondary),
            ),
          ),
      ],
    );
  }
}

class _MonthlyBar extends StatelessWidget {
  const _MonthlyBar({
    required this.label,
    required this.amount,
    required this.maximum,
    required this.color,
  });

  final String label;
  final int amount;
  final int maximum;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ratio = maximum == 0 ? 0.0 : amount / maximum;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            formatCurrency(amount),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                height: maximum == 0 ? 4 : 10 + 56 * ratio,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(8),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

String _metricLabel(_MonthlyMetric metric) => switch (metric) {
  _MonthlyMetric.total => 'Tổng hóa đơn',
  _MonthlyMetric.electricity => 'Tiền điện',
  _MonthlyMetric.water => 'Tiền nước',
  _MonthlyMetric.services => 'Dịch vụ',
};

Color _metricColor(BuildContext context, _MonthlyMetric metric) =>
    switch (metric) {
      _MonthlyMetric.total => context.colors.primary,
      _MonthlyMetric.electricity => Colors.amber.shade700,
      _MonthlyMetric.water => Colors.blue.shade600,
      _MonthlyMetric.services => Colors.purple.shade500,
    };

int _amountFor(TenantPortalInvoice invoice, _MonthlyMetric metric) {
  if (metric == _MonthlyMetric.total) return invoice.subtotal;
  return invoice.items
      .where(
        (item) => switch (metric) {
          _MonthlyMetric.electricity => item.itemType.dbValue == 'electricity',
          _MonthlyMetric.water => item.itemType.dbValue == 'water',
          _MonthlyMetric.services => item.itemType.dbValue == 'service',
          _MonthlyMetric.total => true,
        },
      )
      .fold<int>(0, (sum, item) => sum + item.amount);
}

class _ComparisonLine {
  _ComparisonLine(this.label, this.rank);

  final String label;
  final int rank;
  int amount = 0;
}

class _ComparisonRow {
  const _ComparisonRow({
    required this.label,
    required this.rank,
    required this.previous,
    required this.current,
  });

  final String label;
  final int rank;
  final int? previous;
  final int current;
  int? get difference => previous == null ? null : current - previous!;
}

String _periodKey(DateTime month) =>
    '${month.year}-${month.month.toString().padLeft(2, '0')}';

String _periodLabel(DateTime month) => 'T${month.month}/${month.year}';

String _formatDifference(int difference) {
  if (difference > 0) return '+${formatCurrency(difference)}';
  if (difference < 0) return '-${formatCurrency(-difference)}';
  return formatCurrency(0);
}

List<_ComparisonRow> _comparisonRows(
  TenantPortalInvoice current,
  TenantPortalInvoice? previous,
) {
  Map<String, _ComparisonLine> collect(TenantPortalInvoice invoice) {
    final lines = <String, _ComparisonLine>{};
    for (final item in invoice.items) {
      final description = item.description.trim();
      final isNamedLine =
          item.itemType.dbValue == 'service' ||
          item.itemType.dbValue == 'other';
      final key = isNamedLine
          ? '${item.itemType.dbValue}:${description.toLowerCase()}'
          : item.itemType.dbValue;
      final rank = switch (item.itemType.dbValue) {
        'rent' => 0,
        'electricity' => 1,
        'water' => 2,
        'service' => 3,
        'late_fee' => 4,
        _ => 5,
      };
      final label = switch (item.itemType.dbValue) {
        'service' =>
          description.isEmpty ? 'Dịch vụ khác' : 'Dịch vụ • $description',
        'other' => description.isEmpty ? 'Khác' : 'Khác • $description',
        _ => item.itemType.label,
      };
      final line = lines.putIfAbsent(key, () => _ComparisonLine(label, rank));
      line.amount += item.amount;
    }
    return lines;
  }

  final previousLines = previous == null
      ? <String, _ComparisonLine>{}
      : collect(previous);
  final currentLines = collect(current);
  final keys = {...previousLines.keys, ...currentLines.keys};
  final rows = [
    for (final key in keys)
      _ComparisonRow(
        label: currentLines[key]?.label ?? previousLines[key]!.label,
        rank: currentLines[key]?.rank ?? previousLines[key]!.rank,
        previous: previous == null ? null : previousLines[key]?.amount ?? 0,
        current: currentLines[key]?.amount ?? 0,
      ),
  ];
  rows.sort((a, b) {
    final rank = a.rank.compareTo(b.rank);
    return rank != 0 ? rank : a.label.compareTo(b.label);
  });
  return rows;
}
