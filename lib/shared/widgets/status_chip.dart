import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Chip trạng thái dùng chung — nền nhạt + chữ đậm cùng tông màu,
/// dùng [AppSemanticColor] để nhất quán giữa mọi trang (hóa đơn, hợp
/// đồng, tiền cọc, phòng...). Mỗi trang vẫn tự quyết định MÀU nào ứng
/// với trạng thái nào (domain-specific), chỉ phần hiển thị dùng chung.
class StatusChip extends StatelessWidget {
  const StatusChip(
      {required this.label, required this.color, this.dense = true, super.key});

  final String label;
  final AppSemanticColor color;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final resolved = color.resolve(context);
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: dense ? 10 : 12, vertical: dense ? 4 : 6),
      decoration: BoxDecoration(
        color: resolved.background,
        border: Border.all(color: resolved.foreground.withValues(alpha: .15)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: resolved.foreground,
          fontWeight: FontWeight.w600,
          fontSize: dense ? 12 : 13,
        ),
      ),
    );
  }
}
