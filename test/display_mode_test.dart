import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/state/site_controller.dart';
import 'package:bbs_discuzx/ui/widgets/display_mode.dart';

void main() {
  test('默认显示模式为自动模式', () {
    const state = SiteState();
    expect(state.themeMode, ThemeMode.system);
    expect(DisplayMode.fromThemeMode(state.themeMode), DisplayMode.system);
  });

  test('三档模式名称、图标与 ThemeMode 一一对应', () {
    expect(DisplayMode.values.length, 3);

    expect(DisplayMode.system.label, '自动模式');
    expect(DisplayMode.system.icon, Icons.brightness_auto_outlined);
    expect(DisplayMode.system.themeMode, ThemeMode.system);

    expect(DisplayMode.light.label, '亮模式');
    expect(DisplayMode.light.icon, Icons.light_mode_outlined);
    expect(DisplayMode.light.themeMode, ThemeMode.light);

    expect(DisplayMode.dark.label, '暗黑模式');
    expect(DisplayMode.dark.icon, Icons.dark_mode_outlined);
    expect(DisplayMode.dark.themeMode, ThemeMode.dark);

    for (final mode in DisplayMode.values) {
      expect(DisplayMode.fromThemeMode(mode.themeMode), mode);
    }
  });
}
