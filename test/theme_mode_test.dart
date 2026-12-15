import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:quan_li_nha_tro/core/theme/app_theme.dart';
import 'package:quan_li_nha_tro/core/theme/theme_mode_provider.dart';

double contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stored preference restores and rapid toggles persist in order',
      () async {
    SharedPreferences.setMockInitialValues(
        {ThemeModeController.preferenceKey: 'light'});
    final preferences = await SharedPreferences.getInstance();
    final controller = ThemeModeController(preferences);
    addTearDown(controller.dispose);
    expect(controller.state, ThemeMode.light);
    await Future.wait([
      controller.setMode(ThemeMode.dark),
      controller.setMode(ThemeMode.light),
      controller.setMode(ThemeMode.dark),
    ]);
    await preferences.reload();
    final restored = ThemeModeController(preferences);
    addTearDown(restored.dispose);
    expect(restored.state, ThemeMode.dark);
  });

  test('invalid preferences and unavailable storage leave the theme usable',
      () async {
    SharedPreferences.setMockInitialValues(
        {ThemeModeController.preferenceKey: 123});
    final controller =
        ThemeModeController(await SharedPreferences.getInstance());
    addTearDown(controller.dispose);
    expect(controller.state, ThemeMode.dark);
    final unavailable = ThemeModeController(null);
    addTearDown(unavailable.dispose);
    expect(await unavailable.setMode(ThemeMode.light), isFalse);
    expect(unavailable.state, ThemeMode.light);
  });

  test('both palettes keep text, icon states and semantic labels legible', () {
    for (final theme in [AppTheme.arctic, AppTheme.arcticLight]) {
      final palette = theme.extension<AppPalette>()!;
      final pairs = [
        (palette.textPrimary, palette.surface),
        (palette.textSecondary, palette.surfaceRaised),
        (palette.textSecondary, palette.navigation),
        (palette.primary, palette.navigation),
        (palette.lavender, palette.primarySoft),
        (palette.onPrimary, palette.primary),
        (palette.success, palette.successBg),
        (palette.warning, palette.warningBg),
        (palette.danger, palette.dangerBg),
        (palette.info, palette.infoBg),
      ];
      for (final (foreground, background) in pairs) {
        expect(contrast(foreground, background), greaterThanOrEqualTo(4.5),
            reason: '${palette.brightness}: $foreground on $background');
      }
      final icon = theme.iconButtonTheme.style!.foregroundColor!
          .resolve({WidgetState.selected})!;
      final fill = theme.iconButtonTheme.style!.backgroundColor!
          .resolve({WidgetState.selected})!;
      expect(contrast(icon, fill), greaterThanOrEqualTo(3));
      expect(AppSemanticColor.success.withPalette(palette).foreground,
          palette.success);
    }
  });
}
