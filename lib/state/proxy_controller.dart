import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../core/proxy_manager.dart';

final proxyProvider =
    NotifierProvider<ProxyNotifier, ProxyConfig>(ProxyNotifier.new);

class ProxyNotifier extends Notifier<ProxyConfig> {
  @override
  ProxyConfig build() => ProxyManager.instance.config.value;

  Future<void> save(ProxyConfig next) async {
    state = next;
    await ProxyManager.instance.update(next);
  }

  /// 用当前代理实际请求一次站点信息，验证出口是否可用。
  Future<String> testConnection(ProxyConfig cfg) async {
    if (!cfg.valid) return '请先填写有效的代理地址和端口';
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()
          ..idleTimeout = const Duration(seconds: 3);
        ProxyManager.instance.applyConfig(client, cfg);
        return client;
      },
    );
    try {
      final response = await dio.get<String>('${ApiConfig.baseUrl}/forum/site');
      if (response.statusCode == 200) return '连接成功：${cfg.typeLabel} ${cfg.address}';
      return '代理返回 HTTP ${response.statusCode}';
    } catch (e) {
      return '连接失败：$e';
    } finally {
      dio.close();
    }
  }
}
