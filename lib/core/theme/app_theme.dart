import 'package:flutter/material.dart';
import 'app_palette.dart';
export 'app_palette.dart';

/// Arctic Prism design tokens shared by the authenticated workspace.
class AppTheme {
  AppTheme._();

  // ---------------------------------------------------------------
  // Bảng màu — xem AppColors để dùng lại ở nơi cần màu "sống" (chip
  // trạng thái, biểu đồ...) ngoài những gì ColorScheme cung cấp sẵn.
  // ---------------------------------------------------------------
  static const Color primary = Color(0xFF93C5FD);
  static const Color onPrimary = Color(0xFF10233A);
  static const Color lavender = Color(0xFFC4B5FD);
  static const Color mint = Color(0xFF99F6E4);
  static const Color navigation = Color(0xFF0D1829);
  static const Color primarySoft = Color(0xFF1B304A);
  static const Color primaryDark = Color(0xFF60A5FA);
  static const Color background = Color(0xFF0C1524);
  static const Color surface = Color(0xFF142033);
  static const Color surfaceRaised = Color(0xFF1B2A40);
  static const Color border = Color(0xFF2A3B52);
  static const Color textPrimary = Color(0xFFEAF2FF);
  static const Color textSecondary = Color(0xFFA4B4CC);
  static const String fontFamily = 'Geist';

  static const Color success = mint;
  static const Color successBg = Color(0xFF153C39);
  static const Color warning = Color(0xFFFCD68A);
  static const Color warningBg = Color(0xFF3B3124);
  static const Color danger = Color(0xFFFDA4AF);
  static const Color dangerBg = Color(0xFF3D2633);
  static const Color info = primary;
  static const Color infoBg = Color(0xFF1D3452);
  static const Color neutral = textSecondary;
  static const Color neutralBg = surfaceRaised;

  static const double radiusSm = 12;
  static const double radiusMd = 14;
  static const double radiusLg = 18;

  static ThemeData get arctic => workspace(AppPalette.dark);
  static ThemeData get arcticLight => workspace(AppPalette.light);

  static ThemeData workspace(AppPalette palette) {
    final primary = palette.primary;
    final onPrimary = palette.onPrimary;
    final lavender = palette.lavender;
    final mint = palette.mint;
    final primarySoft = palette.primarySoft;
    final background = palette.background;
    final surface = palette.surface;
    final surfaceRaised = palette.surfaceRaised;
    final border = palette.border;
    final textPrimary = palette.textPrimary;
    final textSecondary = palette.textSecondary;
    final danger = palette.danger;
    final neutralBg = palette.neutralBg;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: palette.brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: lavender,
      onSecondary: palette.isDark ? const Color(0xFF241C43) : Colors.white,
      tertiary: mint,
      onTertiary: palette.isDark ? const Color(0xFF153C39) : Colors.white,
      error: danger,
      onError: palette.isDark ? const Color(0xFF391822) : Colors.white,
      surface: surface,
      onSurface: textPrimary,
      outline: border,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      fontFamily: fontFamily,
      visualDensity: VisualDensity.standard,
    );

    final textTheme = base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        color: textPrimary,
        letterSpacing: -0.3,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: textPrimary,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(color: textPrimary),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(color: textPrimary),
      bodySmall: base.textTheme.bodySmall?.copyWith(color: textSecondary),
      labelLarge:
          base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    );

    return base.copyWith(
      extensions: [palette],
      textTheme: textTheme,
      iconTheme: IconThemeData(color: textSecondary, size: 20),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: const Color(0x4493C5FD),
        selectionHandleColor: primary,
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
          textStyle: const TextStyle(
              fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
          textStyle: const TextStyle(
              fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
          textStyle: const TextStyle(
              fontFamily: fontFamily, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return textSecondary.withValues(alpha: .4);
            }
            if (states.contains(WidgetState.selected)) return lavender;
            if (states.contains(WidgetState.hovered)) return primary;
            return textSecondary;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return primarySoft;
            if (states.contains(WidgetState.hovered)) return surfaceRaised;
            return Colors.transparent;
          }),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm))),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: BorderSide(color: danger),
        ),
        labelStyle: TextStyle(color: textSecondary, fontFamily: fontFamily),
        hintStyle: TextStyle(
            color: textSecondary, fontSize: 13, fontFamily: fontFamily),
        floatingLabelStyle: TextStyle(color: lavender, fontFamily: fontFamily),
        prefixIconColor: textSecondary,
        suffixIconColor: textSecondary,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: neutralBg,
        selectedColor: primarySoft,
        secondarySelectedColor: primarySoft,
        checkmarkColor: primary,
        labelStyle: TextStyle(
            fontFamily: fontFamily,
            color: textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        side: BorderSide.none,
        shape: const StadiumBorder(),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStateProperty.all(surfaceRaised),
        headingRowHeight: 48,
        dataRowMinHeight: 64,
        dataRowMaxHeight: 84,
        horizontalMargin: 22,
        columnSpacing: 28,
        headingTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            color: textPrimary,
            fontSize: 13),
        dataTextStyle:
            TextStyle(fontFamily: fontFamily, color: textPrimary, fontSize: 13),
        dataRowColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primarySoft;
          if (states.contains(WidgetState.hovered)) return surfaceRaised;
          return surface;
        }),
        dividerThickness: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titleTextStyle: textTheme.titleLarge,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceRaised,
        contentTextStyle: TextStyle(color: textPrimary, fontFamily: fontFamily),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm)),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm)),
        selectedColor: primary,
        selectedTileColor: primarySoft,
        iconColor: textSecondary,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: lavender,
        unselectedLabelColor: textSecondary,
        indicatorColor: lavender,
        labelStyle: const TextStyle(
            fontFamily: fontFamily, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(
            fontFamily: fontFamily, fontWeight: FontWeight.w500),
        dividerColor: border,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: textSecondary,
        collapsedIconColor: textSecondary,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceRaised,
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: palette.isDark ? .24 : .12),
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: textPrimary, fontFamily: fontFamily),
        shape: RoundedRectangleBorder(
            side: BorderSide(color: border),
            borderRadius: BorderRadius.circular(radiusMd)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: TextStyle(color: textPrimary, fontFamily: fontFamily),
        menuStyle:
            MenuStyle(backgroundColor: WidgetStatePropertyAll(surfaceRaised)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
            color: surfaceRaised,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(8)),
        textStyle:
            TextStyle(color: textPrimary, fontFamily: fontFamily, fontSize: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.hovered) ? primary : border),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
    );
  }

  /// Light authentication cards sit on their own animated background.
  static ThemeData get light {
    const ink = Color(0xFF25304B);
    const secondaryInk = Color(0xFF69718A);
    const accent = Color(0xFF6554D9);
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: ColorScheme.fromSeed(seedColor: accent),
      scaffoldBackgroundColor: const Color(0xFFF5F7FC),
    );
    return base.copyWith(
      textTheme:
          base.textTheme.apply(bodyColor: ink, displayColor: ink).copyWith(
                headlineSmall: base.textTheme.headlineSmall?.copyWith(
                  color: ink,
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
      iconTheme: const IconThemeData(color: secondaryInk),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8F9FD),
        labelStyle: const TextStyle(color: secondaryInk),
        border:
            OutlineInputBorder(borderRadius: BorderRadius.circular(radiusSm)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
    );
  }
}

/// Màu theo ngữ nghĩa (thành công/cảnh báo/lỗi/trung tính) dùng cho
/// chip trạng thái và biểu đồ — gộp lại một chỗ thay vì mỗi trang tự
/// định nghĩa bảng màu riêng cho từng loại trạng thái (invoice/
/// contract/deposit/room...).
class AppSemanticColor {
  const AppSemanticColor({required this.foreground, required this.background});

  final Color foreground;
  final Color background;

  AppSemanticColor resolve(BuildContext context) => withPalette(context.colors);

  AppSemanticColor withPalette(AppPalette palette) {
    if (identical(this, AppSemanticColor.success)) {
      return AppSemanticColor(
          foreground: palette.success, background: palette.successBg);
    }
    if (identical(this, AppSemanticColor.warning)) {
      return AppSemanticColor(
          foreground: palette.warning, background: palette.warningBg);
    }
    if (identical(this, AppSemanticColor.danger)) {
      return AppSemanticColor(
          foreground: palette.danger, background: palette.dangerBg);
    }
    if (identical(this, AppSemanticColor.info)) {
      return AppSemanticColor(
          foreground: palette.info, background: palette.infoBg);
    }
    if (identical(this, AppSemanticColor.neutral)) {
      return AppSemanticColor(
          foreground: palette.neutral, background: palette.neutralBg);
    }
    return this;
  }

  static const success = AppSemanticColor(
      foreground: AppTheme.success, background: AppTheme.successBg);
  static const warning = AppSemanticColor(
      foreground: AppTheme.warning, background: AppTheme.warningBg);
  static const danger = AppSemanticColor(
      foreground: AppTheme.danger, background: AppTheme.dangerBg);
  static const info =
      AppSemanticColor(foreground: AppTheme.info, background: AppTheme.infoBg);
  static const neutral = AppSemanticColor(
      foreground: AppTheme.neutral, background: AppTheme.neutralBg);
}

/// Khoảng cách chuẩn dùng chung (bội số 4) — để các trang MỚI/được
/// thiết kế lại dùng nhất quán thay vì mỗi nơi một con số tùy ý.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}
