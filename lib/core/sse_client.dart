import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import 'proxy_manager.dart';

enum SseStatus { idle, connecting, connected, reconnecting }

typedef SseEventHandler = void Function(String event, Map<String, dynamic> data);

/// 解析一段标准 SSE 帧（event / data / `: ` 注释心跳）。
/// 返回 null 表示这是一帧注释或缺少合法 JSON 数据。
({String event, Map<String, dynamic> data})? parseSseFrame(String frame) {
  var event = 'message';
  final dataLines = <String>[];
  for (final line in frame.split(RegExp(r'\r?\n'))) {
    if (line.isEmpty || line.startsWith(':')) continue;
    if (line.startsWith('event:')) {
      event = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      dataLines.add(line.substring(5).trimLeft());
    }
  }
  if (dataLines.isEmpty) return null;
  try {
    final decoded = jsonDecode(dataLines.join('\n'));
    if (decoded is Map<String, dynamic>) {
      return (event: event, data: decoded);
    }
  } catch (_) {
    // 忽略非 JSON 帧
  }
  return null;
}

/// 通知 SSE 长连接：带 uid/token 请求头（不把凭据放进 URL），
/// 断线后指数退避自动重连，停止时立即释放底层 HttpClient。
class SseClient {
  SseClient({
    required this.uid,
    required this.token,
    required this.onEvent,
    this.onStatus,
    String? baseUrl,
  }) : baseUrl = baseUrl ?? ApiConfig.baseUrl;

  final String uid;
  final String token;
  final String baseUrl;
  final SseEventHandler onEvent;
  final void Function(SseStatus status)? onStatus;

  HttpClient? _client;
  Timer? _retryTimer;
  bool _stopped = false;
  int _retry = 0;

  bool get isActive => !_stopped;

  void start() {
    if (_stopped) return;
    _open();
  }

  void stop() {
    _stopped = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    _client?.close(force: true);
    _client = null;
    onStatus?.call(SseStatus.idle);
  }

  Future<void> _open() async {
    if (_stopped || uid.isEmpty || token.isEmpty) return;
    final client = ProxyManager.instance.createHttpClient();
    _client = client;
    try {
      onStatus?.call(SseStatus.connecting);
      final request = await client.getUrl(
        Uri.parse('$baseUrl/user/notifications/stream'),
      );
      request.headers
        ..set('uid', uid)
        ..set('token', token)
        ..set('Accept', 'text/event-stream')
        ..set('Cache-Control', 'no-cache');
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('SSE HTTP ${response.statusCode}');
      }
      _retry = 0;
      onStatus?.call(SseStatus.connected);

      String event = 'message';
      final dataLines = <String>[];
      final lines = response
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (_stopped) break;
        if (line.isEmpty) {
          if (dataLines.isNotEmpty) {
            _emit(event, dataLines.join('\n'));
            event = 'message';
            dataLines.clear();
          }
          continue;
        }
        if (line.startsWith(':')) continue;
        if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trimLeft());
        }
      }
    } catch (e) {
      debugPrint('[SSE] connection closed: $e');
    } finally {
      client.close(force: true);
      if (identical(_client, client)) _client = null;
    }
    if (!_stopped) {
      onStatus?.call(SseStatus.reconnecting);
      final seconds = min(30, 2 * (1 << min(_retry++, 4)));
      _retryTimer = Timer(Duration(seconds: seconds), _open);
    }
  }

  void _emit(String event, String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) onEvent(event, decoded);
    } catch (_) {
      // 忽略非 JSON 帧
    }
  }
}
