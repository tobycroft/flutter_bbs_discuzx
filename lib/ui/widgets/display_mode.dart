import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/site_controller.dart';

/// 显示模式三档：自动模式（默认，跟随系统）、亮模式、暗黑模式。
enum DisplayMode {
  system('自动模式', '跟随系统外观', Icons.brightness_auto_outlined),
  light('亮模式', '始终使用浅色外观', Icons.light_mode_outlined),
  dark('暗黑模式', '始终使用深色外观', Icons.dark_mode_outlined);

  const DisplayMode(this.label, this.description, this.icon);

  final String label;
  final String description;
  final IconData icon;

  ThemeMode get themeMode => switch (this) {
        DisplayMode.system => ThemeMode.system,
        DisplayMode.light => ThemeMode.light,
        DisplayMode.dark => ThemeMode.dark,
      };

  static DisplayMode fromThemeMode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => DisplayMode.light,
        ThemeMode.dark => DisplayMode.dark,
        ThemeMode.system => DisplayMode.system,
      };
}

/// AppBar 顶栏的显示模式按钮：图标与当前档位一一对应，
/// 点击弹出三档菜单（自动 / 亮 / 暗黑），当前档位带勾选标记。
class DisplayModeMenuButton extends ConsumerWidget {
  const DisplayModeMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = DisplayMode.fromThemeMode(ref.watch(siteProvider).themeMode);
    return PopupMenuButton<DisplayMode>(
      tooltip: '显示模式：${mode.label}',
      icon: Icon(mode.icon),
      onSelected: (selected) =>
          ref.read(siteProvider.notifier).setThemeMode(selected.themeMode),
      itemBuilder: (context) => DisplayMode.values
          .map(
            (item) => PopupMenuItem<DisplayMode>(
              value: item,
              child: Row(
                children: [
                  Icon(item.icon, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(item.label),
                        Text(
                          item.description,
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (item == mode)
                    Icon(Icons.check_rounded,
                        size: 18, color: Theme.of(context).colorScheme.primary),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}

/// 个人页的三档分段选择器，每档均带对应图标。
class DisplayModeSegment extends ConsumerWidget {
  const DisplayModeSegment({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = DisplayMode.fromThemeMode(ref.watch(siteProvider).themeMode);
    return SegmentedButton<DisplayMode>(
      segments: const [
        ButtonSegment(
          value: DisplayMode.system,
          label: Text('自动模式'),
          icon: Icon(Icons.brightness_auto_outlined, size: 16),
        ),
        ButtonSegment(
          value: DisplayMode.light,
          label: Text('亮模式'),
          icon: Icon(Icons.light_mode_outlined, size: 16),
        ),
        ButtonSegment(
          value: DisplayMode.dark,
          label: Text('暗黑模式'),
          icon: Icon(Icons.dark_mode_outlined, size: 16),
        ),
      ],
      selected: {mode},
      onSelectionChanged: (selection) => ref
          .read(siteProvider.notifier)
          .setThemeMode(selection.first.themeMode),
    );
  }
}
