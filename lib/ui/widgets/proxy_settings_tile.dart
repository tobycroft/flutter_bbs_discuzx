import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/proxy_controller.dart';

/// “我的”页紧凑代理入口：一行显示状态与外部开关，详细配置进入二级页面。
class ProxySettingsTile extends ConsumerWidget {
  const ProxySettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(proxyProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: Icon(Icons.vpn_key_outlined, color: scheme.primary),
      title: const Text('网络代理'),
      subtitle: Text(
        cfg.enabled && cfg.valid
            ? '${cfg.typeLabel} ${cfg.address}'
            : '未启用（直连）· 点击进入配置',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: cfg.enabled && cfg.valid,
            onChanged: (v) async {
              if (!v) {
                await ref
                    .read(proxyProvider.notifier)
                    .save(cfg.copyWith(enabled: false));
                return;
              }
              if (cfg.valid) {
                await ref
                    .read(proxyProvider.notifier)
                    .save(cfg.copyWith(enabled: true));
              } else if (context.mounted) {
                context.push('/proxy');
              }
            },
          ),
          const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
      onTap: () => context.push('/proxy'),
    );
  }
}
