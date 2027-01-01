import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/state/site_controller.dart';
import 'package:bbs_discuzx/ui/widgets/oled_tile.dart';

void main() {
  Directory? tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bbs_oled_');
    await Utils.instance.init(rootOverride: tempDir);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('OLED 主题将所有深灰/深蓝底色压为纯黑，非 OLED 暗色不受影响', () {
    final oled = AppTheme.oled();
    final dark = AppTheme.dark();
    final c = oled.colorScheme;

    for (final color in [
      c.surface,
      c.surfaceDim,
      c.surfaceBright,
      c.surfaceContainerLowest,
      c.surfaceContainerLow,
      c.surfaceContainer,
      c.surfaceContainerHigh,
      c.surfaceContainerHighest,
      c.surfaceTint,
      c.primaryContainer,
      c.secondaryContainer,
      c.tertiaryContainer,
      c.errorContainer,
      oled.scaffoldBackgroundColor,
      oled.appBarTheme.backgroundColor,
      oled.navigationBarTheme.backgroundColor,
      oled.cardTheme.color,
      oled.dialogTheme.backgroundColor,
      oled.bottomSheetTheme.backgroundColor,
      oled.popupMenuTheme.color,
      oled.inputDecorationTheme.fillColor,
      oled.snackBarTheme.backgroundColor,
    ]) {
      expect(color, AppTheme.oledBlack, reason: 'OLED 模式底色必须为纯黑');
    }

    expect(c.brightness, Brightness.dark);
    expect(c.onSurface, dark.colorScheme.onSurface);
    expect(c.onPrimaryContainer, c.primary);
    expect(c.onErrorContainer, c.error);
    expect(c.outlineVariant, dark.colorScheme.outlineVariant);
    expect(dark.colorScheme.surface, isNot(AppTheme.oledBlack));
    expect(AppTheme.light().colorScheme.brightness, Brightness.light);
  });

  test('OLED 开关默认关闭且兼容首帧缓存解析', () {
    const state = SiteState();
    expect(state.oledOptimized, isFalse);
    expect(state.copyWith(oledOptimized: true).oledOptimized, isTrue);

    expect(oledOptimizedFromRaw(true), isTrue);
    expect(oledOptimizedFromRaw('true'), isTrue);
    expect(oledOptimizedFromRaw(false), isFalse);
    expect(oledOptimizedFromRaw('false'), isFalse);
    expect(oledOptimizedFromRaw(null), isFalse);
  });

  testWidgets('OLED 开关开启后自动切暗黑模式并持久化，点开关不重复触发', (tester) async {
    SharedPreferences.setMockInitialValues({'bbs_oled_optimized': false});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: OledOptimizedTile())),
    ));
    await tester.pumpAndSettle();

    expect(find.text('OLED 优化'), findsOneWidget);
    expect(container.read(siteProvider).oledOptimized, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));

    expect(container.read(siteProvider).oledOptimized, isTrue);
    expect(container.read(siteProvider).themeMode, ThemeMode.dark);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getBool('bbs_oled_optimized'), isTrue);
    expect(prefs.getString('bbs_theme_mode'), 'dark');

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(container.read(siteProvider).oledOptimized, isFalse);
    expect(container.read(siteProvider).themeMode, ThemeMode.dark);
  });
}
