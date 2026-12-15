import 'package:quan_li_nha_tro/core/theme/app_icons.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

class LoadFailure extends StatelessWidget {
  const LoadFailure({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(AppIcons.cloudOff,
              size: 28, color: context.colors.textSecondary),
          const SizedBox(height: 10),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          Text('Kiểm tra kết nối rồi thử lại.',
              textAlign: TextAlign.center,
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 12)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(AppIcons.refresh, size: 17),
              label: const Text('Thử lại')),
        ]),
      );
}
