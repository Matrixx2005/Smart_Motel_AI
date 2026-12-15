import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_provider.dart';

Future<void> toggleWorkspaceTheme(BuildContext context, WidgetRef ref) async {
  final mode = ref.read(themeModeProvider);
  final isDark =
      mode == ThemeMode.system ? context.colors.isDark : mode == ThemeMode.dark;
  final saved = await ref
      .read(themeModeProvider.notifier)
      .setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  if (!saved && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text(
          'Đã đổi giao diện. Trình duyệt chưa lưu được lựa chọn cho lần mở sau.'),
    ));
  }
}

class WorkspaceThemeToggle extends ConsumerWidget {
  const WorkspaceThemeToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final isDark = mode == ThemeMode.system
        ? context.colors.isDark
        : mode == ThemeMode.dark;
    return IconButton(
      tooltip:
          isDark ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối',
      onPressed: () => toggleWorkspaceTheme(context, ref),
      icon: Icon(isDark ? AppIcons.lightMode : AppIcons.darkMode),
    );
  }
}
