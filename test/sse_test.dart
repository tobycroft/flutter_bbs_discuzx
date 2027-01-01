import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/core/sse_client.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/state/site_controller.dart';

void main() {
  Directory? tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('bbs_sse_');
    await Utils.instance.init(rootOverride: tempDir);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('解析标准 SSE 帧、忽略心跳注释与非法 JSON', () {
    final frame = parseSseFrame(
      ': ping\n\nevent: notification\ndata: {"unread":2,"item":{"id":9}}\n\n',
    );
    expect(frame?.event, 'notification');
    expect(frame?.data['unread'], 2);
    expect(frame?.data['item']['id'], 9);

    expect(parseSseFrame(': ping'), isNull);
    expect(parseSseFrame('event: unread\ndata: not-json'), isNull);
    expect(parseSseFrame('event: unread\ndata: {"count":0}')?.data['count'], 0);
  });

  test('SSE 事件更新未读数并触发通知列表刷新', () {
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(
        ApiClient(baseUrl: 'http://127.0.0.1:1'),
      ),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(siteProvider.notifier);

    notifier.onNotificationEvent('ready', {'count': 3});
    expect(container.read(siteProvider).unreadNotify, 3);
    expect(container.read(siteProvider).notificationVersion, 0);

    notifier.onNotificationEvent('unread', {'count': 0});
    expect(container.read(siteProvider).unreadNotify, 0);

    notifier.onNotificationEvent('notification', {
      'unread': 2,
      'item': {'id': 10},
    });
    expect(container.read(siteProvider).unreadNotify, 2);
    expect(container.read(siteProvider).notificationVersion, 1);
  });
}
