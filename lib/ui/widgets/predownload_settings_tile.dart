import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/predownload_controller.dart';

/// 「我的」页预下载一级入口：左侧名称与细节说明，右侧总开关。
/// 点击整行（开关除外）进入二级细节设置页。
class PreDownloadSettingsTile extends ConsumerWidget {
  const PreDownloadSettingsTile({super.key, this.contentPadding});

  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(preDownloadProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: contentPadding,
      leading: Icon(Icons.cloud_download_outlined, color: scheme.primary),
      title: const Text('预下载'),
      subtitle: Text(
        '点击进入细节设置',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      trailing: Switch(
        value: state.enabled,
        onChanged: (value) =>
            ref.read(preDownloadProvider.notifier).setEnabled(value),
      ),
      onTap: () => context.push('/predownload-settings'),
    );
  }
}
