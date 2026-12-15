import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../billing/domain/meter_type.dart';
import '../../domain/tenant_portal_data.dart';

String _fmtNum(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);

/// Mục "Chỉ số điện nước" — chi tiết chỉ số ĐÃ GHI của phòng (tối đa 6
/// kỳ gần nhất mỗi loại đồng hồ), gồm chỉ số cũ/mới và lượng tiêu thụ
/// — khác với `TenantPortalInvoicesSection` chỉ cho biết SỐ TIỀN đã
/// tính ra, mục này cho biết CHỈ SỐ đã ghi để người thuê tự đối chiếu.
/// Ẩn hoàn toàn khi [showBilling] = false (ẩn ở tầng SQL).
class TenantPortalMeterReadingsSection extends StatelessWidget {
  const TenantPortalMeterReadingsSection({
    super.key,
    required this.readings,
    required this.showBilling,
    this.historyLimited = false,
  });

  final List<TenantPortalMeterReading> readings;
  final bool showBilling;
  final bool historyLimited;

  @override
  Widget build(BuildContext context) {
    if (!showBilling) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lịch sử điện nước theo tháng',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Hiển thị tối đa ${historyLimited ? 6 : 12} kỳ gần nhất. Mức tiêu thụ được tính từ chênh lệch chỉ số giữa hai kỳ liên tiếp.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (historyLimited)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Hiện lịch sử chỉ hiển thị tối đa 6 kỳ gần nhất. Liên hệ chủ trọ nếu cần kiểm tra các kỳ cũ hơn.',
              ),
            ),
          ),
        if (readings.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Chưa có chỉ số nào được ghi.',
                style: TextStyle(color: context.colors.textSecondary)),
          )
        else
          Card(
            child: Column(
              children: [
                for (final reading in readings)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      reading.meterType == MeterType.electricity
                          ? AppIcons.bolt
                          : AppIcons.waterDrop,
                    ),
                    title: Text(
                      '${reading.meterType.label} • Tháng ${reading.periodMonth.month}/${reading.periodMonth.year}',
                    ),
                    subtitle: Text(
                      reading.previousValue == null
                          ? 'Chỉ số: ${_fmtNum(reading.readingValue)} ${reading.meterType.unit}'
                          : '${_fmtNum(reading.previousValue!)} → ${_fmtNum(reading.readingValue)} '
                              '${reading.meterType.unit}',
                    ),
                    trailing: reading.consumption != null
                        ? Text(
                            'Tiêu thụ: ${_fmtNum(reading.consumption!)} ${reading.meterType.unit}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          )
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
