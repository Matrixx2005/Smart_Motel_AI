import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Semantic colors for every workspace surface, including custom painters.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.lavender,
    required this.mint,
    required this.navigation,
    required this.primarySoft,
    required this.primaryDark,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
    required this.info,
    required this.infoBg,
    required this.neutral,
    required this.neutralBg,
  });

  final Brightness brightness;
  final Color primary;
  final Color onPrimary;
  final Color lavender;
  final Color mint;
  final Color navigation;
  final Color primarySoft;
  final Color primaryDark;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;
  final Color info;
  final Color infoBg;
  final Color neutral;
  final Color neutralBg;

  bool get isDark => brightness == Brightness.dark;

  static const dark = AppPalette(
    brightness: Brightness.dark,
    primary: AppTheme.primary,
    onPrimary: AppTheme.onPrimary,
    lavender: AppTheme.lavender,
    mint: AppTheme.mint,
    navigation: AppTheme.navigation,
    primarySoft: AppTheme.primarySoft,
    primaryDark: AppTheme.primaryDark,
    background: AppTheme.background,
    surface: AppTheme.surface,
    surfaceRaised: AppTheme.surfaceRaised,
    border: AppTheme.border,
    textPrimary: AppTheme.textPrimary,
    textSecondary: AppTheme.textSecondary,
    success: AppTheme.success,
    successBg: AppTheme.successBg,
    warning: AppTheme.warning,
    warningBg: AppTheme.warningBg,
    danger: AppTheme.danger,
    dangerBg: AppTheme.dangerBg,
    info: AppTheme.info,
    infoBg: AppTheme.infoBg,
    neutral: AppTheme.neutral,
    neutralBg: AppTheme.neutralBg,
  );

  static const light = AppPalette(
    brightness: Brightness.light,
    primary: Color(0xFF215CAD),
    onPrimary: Color(0xFFFFFFFF),
    lavender: Color(0xFF6E4DAF),
    mint: Color(0xFF0D7867),
    navigation: Color(0xFFEEF4FC),
    primarySoft: Color(0xFFE4EFFC),
    primaryDark: Color(0xFF1B4A8A),
    background: Color(0xFFF4F7FC),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFEAF0F9),
    border: Color(0xFFB8C9DE),
    textPrimary: Color(0xFF172A43),
    textSecondary: Color(0xFF4D617B),
    success: Color(0xFF0D7867),
    successBg: Color(0xFFDDF5EE),
    warning: Color(0xFF936016),
    warningBg: Color(0xFFFFF0D5),
    danger: Color(0xFFB42342),
    dangerBg: Color(0xFFFFE9EF),
    info: Color(0xFF215CAD),
    infoBg: Color(0xFFE4EFFC),
    neutral: Color(0xFF4D617B),
    neutralBg: Color(0xFFEAF0F9),
  );

  @override
  AppPalette copyWith({
    Brightness? brightness,
    Color? primary,
    Color? onPrimary,
    Color? lavender,
    Color? mint,
    Color? navigation,
    Color? primarySoft,
    Color? primaryDark,
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? danger,
    Color? dangerBg,
    Color? info,
    Color? infoBg,
    Color? neutral,
    Color? neutralBg,
  }) =>
      AppPalette(
        brightness: brightness ?? this.brightness,
        primary: primary ?? this.primary,
        onPrimary: onPrimary ?? this.onPrimary,
        lavender: lavender ?? this.lavender,
        mint: mint ?? this.mint,
        navigation: navigation ?? this.navigation,
        primarySoft: primarySoft ?? this.primarySoft,
        primaryDark: primaryDark ?? this.primaryDark,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        surfaceRaised: surfaceRaised ?? this.surfaceRaised,
        border: border ?? this.border,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
        success: success ?? this.success,
        successBg: successBg ?? this.successBg,
        warning: warning ?? this.warning,
        warningBg: warningBg ?? this.warningBg,
        danger: danger ?? this.danger,
        dangerBg: dangerBg ?? this.dangerBg,
        info: info ?? this.info,
        infoBg: infoBg ?? this.infoBg,
        neutral: neutral ?? this.neutral,
        neutralBg: neutralBg ?? this.neutralBg,
      );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      brightness: t < .5 ? brightness : other.brightness,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      lavender: Color.lerp(lavender, other.lavender, t)!,
      mint: Color.lerp(mint, other.mint, t)!,
      navigation: Color.lerp(navigation, other.navigation, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      primaryDark: Color.lerp(primaryDark, other.primaryDark, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      success: Color.lerp(success, other.success, t)!,
      successBg: Color.lerp(successBg, other.successBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoBg: Color.lerp(infoBg, other.infoBg, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
      neutralBg: Color.lerp(neutralBg, other.neutralBg, t)!,
    );
  }
}

extension WorkspacePalette on BuildContext {
  AppPalette get colors {
    final theme = Theme.of(this);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark
            ? AppPalette.dark
            : AppPalette.light);
  }
}
