import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socks5_proxy/socks_client.dart';

/// 代理类型：HTTP(S) CONNECT 代理与 SOCKS5 代理。
enum ProxyType { http, socks5 }

/// 用户自定义的出口代理配置。
class ProxyConfig {
  const ProxyConfig({
    this.enabled = false,
    this.type = ProxyType.http,
    this.host = '',
    this.port = 0,
    this.username = '',
    this.password = '',
  });

  final bool enabled;
  final ProxyType type;
  final String host;
  final int port;
  final String username;
  final String password;

  bool get valid =>
      enabled && host.isNotEmpty && port > 0 && port <= 65535;

  String get address => '$host:$port';
  String get typeLabel => type == ProxyType.socks5 ? 'SOCKS5' : 'HTTP';

  ProxyConfig copyWith({
    bool? enabled,
    ProxyType? type,
    String? host,
    int? port,
    String? username,
    String? password,
  }) =>
      ProxyConfig(
        enabled: enabled ?? this.enabled,
        type: type ?? this.type,
        host: host ?? this.host,
        port: port ?? this.port,
        username: username ?? this.username,
        password: password ?? this.password,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'type': type.name,
        'host': host,
        'port': port,
        'username': username,
        'password': password,
      };

  factory ProxyConfig.fromJson(Map<String, dynamic> json) => ProxyConfig(
        enabled: json['enabled'] == true,
        type: json['type'] == 'socks5' ? ProxyType.socks5 : ProxyType.http,
        host: '${json['host'] ?? ''}',
        port: int.tryParse('${json['port'] ?? 0}') ?? 0,
        username: '${json['username'] ?? ''}',
        password: '${json['password'] ?? ''}',
      );
}

/// 全局代理管理器：启动阶段读取配置，所有 HttpClient（论坛 API、图片缓存、
/// 自更新）统一经此配置出口，切换开关后立即生效于新建连接。
class ProxyManager {
  ProxyManager._();

  static final ProxyManager instance = ProxyManager._();

  static const _prefsKey = 'bbs_network_proxy';

  final ValueNotifier<ProxyConfig> config =
      ValueNotifier<ProxyConfig>(const ProxyConfig());
  final List<void Function(ProxyConfig)> _listeners = [];

  void addListener(void Function(ProxyConfig) listener) {
    _listeners.add(listener);
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        config.value = ProxyConfig.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      }
    } catch (_) {
      // 配置损坏时保持直连。
    }
  }

  Future<void> update(ProxyConfig next) async {
    config.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // 持久化失败不影响本次会话生效。
    }
    for (final listener in List<void Function(ProxyConfig)>.from(_listeners)) {
      listener(next);
    }
  }

  /// 把当前代理配置应用到指定的 Dart HttpClient。
  void apply(HttpClient client) => applyConfig(client, config.value);

  /// Dart HttpClient.findProxy 使用的代理指令。
  static String directive(ProxyConfig cfg) {
    if (!cfg.valid) return 'DIRECT';
    return cfg.type == ProxyType.http ? 'PROXY ${cfg.host}:${cfg.port}' : 'DIRECT';
  }

  /// 把指定代理配置应用到指定的 Dart HttpClient。
  void applyConfig(HttpClient client, ProxyConfig cfg) {
    client.findProxy = (_) => directive(cfg);
    if (!cfg.valid) return;
    if (cfg.type == ProxyType.http) {
      if (cfg.username.isNotEmpty) {
        client.addProxyCredentials(
          cfg.host,
          cfg.port,
          '',
          HttpClientBasicCredentials(cfg.username, cfg.password),
        );
      }
      return;
    }
    SocksTCPClient.assignToHttpClient(client, [
      ProxySettings(
        InternetAddress(cfg.host),
        cfg.port,
        username: cfg.username.isEmpty ? null : cfg.username,
        password: cfg.username.isEmpty ? null : cfg.password,
      ),
    ]);
  }

  /// 创建已经绑定当前代理配置的 HttpClient。
  HttpClient createHttpClient() {
    final client = HttpClient()
      ..idleTimeout = const Duration(seconds: 3);
    apply(client);
    return client;
  }
}

/// 兜底覆盖所有通过 dart:io HttpClient 发起的请求（包括未显式配置的依赖）。
class ProxyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    ProxyManager.instance.apply(client);
    return client;
  }
}
