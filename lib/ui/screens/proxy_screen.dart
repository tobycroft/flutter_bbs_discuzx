import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/proxy_manager.dart';
import '../../state/proxy_controller.dart';

/// 网络代理详细配置二级页面：HTTP / SOCKS5、主机、端口、可选账号密码与连通性测试。
/// 覆盖论坛接口请求、图片缓存下载以及 APP 自更新。
class ProxyScreen extends ConsumerStatefulWidget {
  const ProxyScreen({super.key});

  @override
  ConsumerState<ProxyScreen> createState() => _ProxyScreenState();
}

class _ProxyScreenState extends ConsumerState<ProxyScreen> {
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
    return Scaffold(
      appBar: AppBar(title: const Text('网络代理')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.vpn_key_outlined),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('启用代理',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                      Switch(
                        value: _enabled,
                        onChanged: (v) => _save(enabled: v),
                      ),
                    ],
                  ),
                  Text(
                    '开启后论坛帖子、头像图片与 APP 自更新均走所选代理；'
                    '人机验证 WebView 由系统内核加载，不受 Dart 代理控制。',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 12),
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
                  const SizedBox(height: 10),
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
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: () => _save(enabled: _enabled),
                        child: const Text('保存'),
                      ),
                      const SizedBox(width: 10),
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
                    const SizedBox(height: 10),
                    Text(_status,
                        style: TextStyle(fontSize: 12, color: scheme.primary)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
