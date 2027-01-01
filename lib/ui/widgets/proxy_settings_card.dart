import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/proxy_manager.dart';
import '../../state/proxy_controller.dart';

/// “我的”页通用网络代理设置：未登录也可配置，HTTP / SOCKS5 代理覆盖论坛
/// 接口请求、图片缓存下载以及 APP 自更新。
class ProxySettingsCard extends ConsumerStatefulWidget {
  const ProxySettingsCard({super.key});

  @override
  ConsumerState<ProxySettingsCard> createState() => _ProxySettingsCardState();
}

class _ProxySettingsCardState extends ConsumerState<ProxySettingsCard> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _enabled = false;
  ProxyType _type = ProxyType.http;
  bool _testing = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    final cfg = ProxyManager.instance.config.value;
    _enabled = cfg.enabled;
    _type = cfg.type;
    _host.text = cfg.host;
    _port.text = cfg.port > 0 ? '${cfg.port}' : '';
    _username.text = cfg.username;
    _password.text = cfg.password;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  ProxyConfig _collect({required bool enabled}) => ProxyConfig(
        enabled: enabled,
        type: _type,
        host: _host.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 0,
        username: _username.text.trim(),
        password: _password.text,
      );

  Future<bool> _save({required bool enabled}) async {
    final cfg = _collect(enabled: enabled);
    if (cfg.enabled && !cfg.valid) {
      setState(() => _status = '请填写有效的代理主机和端口（1~65535）');
      return false;
    }
    setState(() => _status = '');
    await ref.read(proxyProvider.notifier).save(cfg);
    if (!mounted) return true;
    setState(() {
      _enabled = cfg.enabled;
      _status = cfg.enabled ? '代理已启用：${cfg.typeLabel} ${cfg.address}' : '已切回直连';
    });
    return true;
  }

  Future<void> _test() async {
    if (!await _save(enabled: true)) return;
    setState(() => _testing = true);
    final result = await ref
        .read(proxyProvider.notifier)
        .testConnection(_collect(enabled: true));
    if (!mounted) return;
    setState(() {
      _testing = false;
      _status = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ref.watch(proxyProvider);
    return Card(
      margin: const EdgeInsets.all(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.vpn_key_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('网络代理',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
                Switch(
                  value: _enabled,
                  onChanged: (v) => _save(enabled: v),
                ),
              ],
            ),
            Text(
              '开启后论坛帖子、头像图片与 APP 自更新均走所选代理',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('HTTP'),
                  selected: _type == ProxyType.http,
                  onSelected: (_) => setState(() => _type = ProxyType.http),
                ),
                ChoiceChip(
                  label: const Text('SOCKS5'),
                  selected: _type == ProxyType.socks5,
                  onSelected: (_) => setState(() => _type = ProxyType.socks5),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _host,
                    decoration: const InputDecoration(
                      labelText: '代理主机',
                      hintText: '127.0.0.1 或域名',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '端口',
                      hintText: '7890',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: '用户名（可选）',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '密码（可选）',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => _save(enabled: _enabled),
                  child: const Text('保存'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _testing ? null : _test,
                  icon: _testing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_outlined),
                  label: const Text('测试连接'),
                ),
              ],
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_status,
                  style: TextStyle(fontSize: 12, color: scheme.primary)),
            ],
          ],
        ),
      ),
    );
  }
}
