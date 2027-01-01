import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/sse_client.dart';
import 'auth_controller.dart';
import 'site_controller.dart';

/// 常驻的通知 SSE 连接：登录即建连，退出/登录失效即断开；
/// 收到的 ready / unread / notification 事件统一写入 siteProvider。
final notificationStreamProvider = Provider<void>((ref) {
  SseClient? client;

  void sync(AuthState auth) {
    final canConnect = auth.isLogin && !auth.initializing;
    if (!canConnect) {
      client?.stop();
      client = null;
      return;
    }
    final current = client;
    if (current != null && current.uid == auth.uid && current.token == auth.token) {
      return;
    }
    current?.stop();
    final next = SseClient(
      uid: auth.uid,
      token: auth.token,
      onEvent: (event, data) =>
          ref.read(siteProvider.notifier).onNotificationEvent(event, data),
    );
    client = next;
    next.start();
  }

  ref.listen(authProvider, (_, next) => sync(next));
  sync(ref.read(authProvider));
  ref.onDispose(() => client?.stop());
});
