import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_update.dart';
import '../../state/update_controller.dart';

/// 挂在 MaterialApp.builder 上，监听更新状态并弹出 Material 3 更新对话框。
class UpdatePromptOverlay extends ConsumerStatefulWidget {
  const UpdatePromptOverlay({super.key});

  @override
  ConsumerState<UpdatePromptOverlay> createState() =>
      _UpdatePromptOverlayState();
}

class _UpdatePromptOverlayState extends ConsumerState<UpdatePromptOverlay> {
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    ref.listen(updateProvider, (_, next) => _sync(next));
  }

  void _sync(UpdateState state) {
    if (state.showDialog && !_dialogOpen) {
      _dialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openDialog());
    } else if (!state.showDialog && _dialogOpen) {
      _dialogOpen = false;
      final navigator = Navigator.of(context, rootNavigator: true);
      if (navigator.canPop()) navigator.pop();
    }
  }

  Future<void> _openDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => const _UpdateDialog(),
    );
    _dialogOpen = false;
    if (mounted && ref.read(updateProvider).showDialog) {
      ref.read(updateProvider.notifier).dismiss();
    }
  }

  @override
  Widget build(BuildContext context) => const IgnorePointer(
        ignoring: true,
        child: SizedBox.shrink(),
      );
}

class _UpdateDialog extends ConsumerWidget {
  const _UpdateDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateProvider);
    final info = state.info;
    final scheme = Theme.of(context).colorScheme;
    final mandatory =
        info != null && isMandatoryUpdate(info, state.currentCode);
    final busy = state.status == UpdateStatus.downloading ||
        state.status == UpdateStatus.installing;
    final error = state.error;

    return PopScope<void>(
      canPop: !mandatory && !busy,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.system_update_rounded, color: scheme.primary),
            const SizedBox(width: 10),
            const Text('发现新版本'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info != null) ...[
              Text(
                '${state.currentVersion.isEmpty ? '' : '当前 ${state.currentVersion}  →  '}${info.displayVersion}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (info.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('更新说明：${info.notes}'),
              ],
              if (info.apkSize > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '安装包大小：${(info.apkSize / 1048576).toStringAsFixed(1)} MB',
                  style: TextStyle(color: scheme.outline, fontSize: 12),
                ),
              ],
            ],
            if (state.status == UpdateStatus.downloading ||
                state.status == UpdateStatus.installing) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: state.progress),
              const SizedBox(height: 8),
              Text(
                state.status == UpdateStatus.installing
                    ? '下载完成，正在安装…'
                    : '下载中 ${(state.progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(color: scheme.outline, fontSize: 12),
              ),
            ],
            if (error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(error, style: TextStyle(color: scheme.error, fontSize: 13)),
            ],
          ],
        ),
        actions: [
          if (!mandatory && !busy && info != null)
            TextButton(
              onPressed: () => ref.read(updateProvider.notifier).skipThisVersion(),
              child: const Text('跳过此版本'),
            ),
          if (!mandatory && !busy)
            TextButton(
              onPressed: () => ref.read(updateProvider.notifier).dismiss(),
              child: const Text('稍后'),
            ),
          if (info != null && state.status != UpdateStatus.installing)
            FilledButton(
              onPressed: busy
                  ? null
                  : () =>
                      ref.read(updateProvider.notifier).downloadAndInstall(),
              child: Text(busy ? '更新中…' : '立即更新'),
            ),
          if (info == null)
            TextButton(
              onPressed: () => ref.read(updateProvider.notifier).dismiss(),
              child: const Text('知道了'),
            ),
        ],
      ),
    );
  }
}
