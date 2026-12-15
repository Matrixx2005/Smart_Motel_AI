import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'workspace_motion.dart';

class StatCard extends StatelessWidget {
  const StatCard(
      {super.key,
      required this.title,
      required this.value,
      required this.icon,
      this.color,
      this.trailing});
  final String title, value;
  final IconData icon;
  final Color? color;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? context.colors.primary;
    return WorkspaceHover(
        child: Card(
            child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: resolvedColor.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: resolvedColor, size: 20)),
          const Spacer(),
          if (trailing != null) trailing!,
        ]),
        const SizedBox(height: 16),
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 7),
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(
                    fontSize: 28,
                    letterSpacing: -1,
                    fontWeight: FontWeight.w700,
                    color: context.colors.textPrimary))),
      ]),
    )));
  }
}
