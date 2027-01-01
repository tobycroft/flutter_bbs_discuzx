import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/site_controller.dart';

/// 「我的」页的 OLED 优化开关：开启后把原本的深灰、深蓝底色统一改为纯黑，
/// 并自动切到暗黑外观，使 OLED 省电效果立即生效。
class OledOptimizedTile extends ConsumerWidget {
  const OledOptimizedTile({super.key, this.contentPadding});

  /// 嵌在个人卡片内时传 EdgeInsets.zero，与卡片内其他条目对齐。
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(siteProvider).oledOptimized;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: contentPadding,
      leading: Icon(Icons.battery_saver_outlined, color: scheme.primary),
      title: const Text('OLED 优化'),
      subtitle: Text(
        '深色界面的深灰、深蓝底色改为纯黑，更省电',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      trailing: Switch(
        value: enabled,
        onChanged: (value) =>
            ref.read(siteProvider.notifier).setOledOptimized(value),
      ),
      onTap: () => ref.read(siteProvider.notifier).setOledOptimized(!enabled),
    );
  }
}
