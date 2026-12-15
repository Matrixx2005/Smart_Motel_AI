import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Tiêu đề một khối nội dung trong trang — tên khối + mô tả phụ tùy
/// chọn bên trái, nút hành động (nếu có) bên phải. Dùng cho các khối
/// lớn trong trang (không phải AppBar).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.subtitle,
    this.action,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                      color: context.colors.textSecondary, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        if (action != null) action!,
      ],
    );
  }
}
