import 'package:flutter/material.dart';

/// Material 3 主题：浅色 / 深色 / OLED 纯黑，Android 12+ 跟随系统动态配色。
class AppTheme {
  static const Color seed = Color(0xFF2B7CFF);

  /// OLED 优化使用的纯黑：所有原本的深灰、深蓝底色均压成纯黑以省电。
  static const Color oledBlack = Color(0xFF000000);

  static ThemeData light([Color? seedColor]) => _build(
        seedColor ?? seed,
        Brightness.light,
      );

  static ThemeData dark({Color? seedColor, bool oled = false}) => _build(
        seedColor ?? seed,
        Brightness.dark,
        oled: oled,
      );

  /// 直接构造暗色 OLED 主题，便于单独取用与测试。
  static ThemeData oled([Color? seedColor]) => dark(
        seedColor: seedColor,
        oled: true,
      );

  /// 把暗色主题中所有深灰/深蓝底色与容器色统一替换为纯黑。
  /// 文字前景、强调色与细边框保留，保证纯黑背景上的可读性。
  static ColorScheme _oledScheme(ColorScheme s) => s.copyWith(
        surface: oledBlack,
        surfaceDim: oledBlack,
        surfaceBright: oledBlack,
        // 兼容仍读取废弃别名 surfaceVariant / background 的组件。
        // ignore: deprecated_member_use
        surfaceVariant: oledBlack,
        surfaceContainerLowest: oledBlack,
        surfaceContainerLow: oledBlack,
        surfaceContainer: oledBlack,
        surfaceContainerHigh: oledBlack,
        surfaceContainerHighest: oledBlack,
        surfaceTint: oledBlack,
        // ignore: deprecated_member_use
        background: oledBlack,
        // 标签、徽章、引用块、代码块等深色容器底色也改为纯黑，
        // 对应前景色换用浅色强调色，避免文字与背景对比度不足。
        primaryContainer: oledBlack,
        onPrimaryContainer: s.primary,
        secondaryContainer: oledBlack,
        onSecondaryContainer: s.secondary,
        tertiaryContainer: oledBlack,
        onTertiaryContainer: s.tertiary,
        errorContainer: oledBlack,
        onErrorContainer: s.error,
      );

  static ThemeData _build(
    Color seedColor,
    Brightness brightness, {
    bool oled = false,
  }) {
    final base = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final scheme = oled ? _oledScheme(base) : base;
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        titleTextStyle: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: oled ? oledBlack : scheme.surfaceContainerLow,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: 11,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : FontWeight.w400,
            )),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: oled ? oledBlack : scheme.surfaceContainerLow,
      ),
      cardTheme: CardThemeData(
        color: oled ? oledBlack : scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(
              alpha: oled ? 0.55 : (isDark ? 0.4 : 0.6),
            ),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: oled ? oledBlack : null,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: oled ? oledBlack : null,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: oled ? oledBlack : null,
        surfaceTintColor: Colors.transparent,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: oled
            ? BoxDecoration(
                color: oledBlack,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: scheme.outlineVariant),
              )
            : null,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: oled
            ? oledBlack
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // 不能用 Size.fromHeight（minWidth 为 infinity），
          // 否则与 Expanded 同处一行时会触发无限宽度布局异常。
          minimumSize: const Size(64, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: oled ? 0.45 : 0.6),
        space: 1,
        thickness: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: oled ? oledBlack : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      visualDensity: VisualDensity.comfortable,
    );
  }
}
