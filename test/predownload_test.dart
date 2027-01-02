import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/core/predownload_engine.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/state/predownload_controller.dart';
import 'package:bbs_discuzx/ui/screens/predownload_settings_screen.dart';
import 'package:bbs_discuzx/ui/widgets/predownload_settings_tile.dart';

void main() {
  late Directory tempCache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Utils.instance.clearMeta();
    tempCache = Directory.systemTemp.createTempSync('bbs_predownload_test');
    await Utils.instance.init(rootOverride: tempCache);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempCache.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('预下载设置状态与联动', () {
    test('默认关闭、线程为 1，支持解析旧值与非法值', () {
      const state = PreDownloadState();
      expect(state.enabled, isFalse);
      expect(state.threadEnabled, isTrue);
      expect(state.imageEnabled, isFalse);
      expect(state.concurrency, 1);

      expect(
        PreDownloadState.fromRaw('{"enabled":true,"concurrency":99}')
            .concurrency,
        16,
      );
      expect(
        PreDownloadState.fromRaw({'enabled': 'true', 'concurrency': 0})
            .concurrency,
        1,
      );
      expect(
        PreDownloadState.fromRaw({'thread_enabled': false, 'image_enabled': true})
            .threadEnabled,
        isTrue,
      );
      expect(PreDownloadState.fromRaw('not-json').enabled, isFalse);
    });

    test('主开关打开启用全部功能，关闭保留细节配置', () {
      const off = PreDownloadState();
      final on = off.withMaster(true);
      expect(on.enabled, isTrue);
      expect(on.threadEnabled, isTrue);
      expect(on.imageEnabled, isTrue);

      final backOff = on.withMaster(false);
      expect(backOff.enabled, isFalse);
      expect(backOff.threadEnabled, isTrue);
      expect(backOff.imageEnabled, isTrue);
    });

    test('图片开启自动开启帖子；只开帖子不强制开图片；关帖子连带关图片', () {
      const base = PreDownloadState();
      final onlyThread = base.withDetails(thread: true);
      expect(onlyThread.threadEnabled, isTrue);
      expect(onlyThread.imageEnabled, isFalse);

      final withImage = onlyThread.withDetails(image: true);
      expect(withImage.threadEnabled, isTrue);
      expect(withImage.imageEnabled, isTrue);

      final directImage = base.withDetails(image: true);
      expect(directImage.threadEnabled, isTrue);
      expect(directImage.imageEnabled, isTrue);

      final closeThread = withImage.withDetails(thread: false);
      expect(closeThread.threadEnabled, isFalse);
      expect(closeThread.imageEnabled, isFalse);
      expect(
        PreDownloadState.fromRaw(jsonEncode(closeThread.toJson())).imageEnabled,
        isFalse,
      );
    });
  });

  group('预下载纯函数', () {
    test('首页内容指纹随发帖与回复变化', () {
      final a = [
        ThreadRow.fromJson({'tid': 1, 'dateline': 100, 'lastpost': 100, 'replies': 0}),
      ];
      expect(homeSignature(a), homeSignature([
        ThreadRow.fromJson({'tid': 1, 'dateline': 100, 'lastpost': 100, 'replies': 0}),
      ]));
      expect(homeSignature(a), isNot(homeSignature([
        ThreadRow.fromJson({'tid': 1, 'dateline': 100, 'lastpost': 120, 'replies': 2}),
      ])));
      expect(homeSignature(a), isNot(homeSignature([
        ...a,
        ThreadRow.fromJson({'tid': 2, 'dateline': 101, 'lastpost': 101, 'replies': 0}),
      ])));
    });

    test('提取正文、楼层和附件中的图片并按缓存键去重', () {
      final detail = ThreadDetail.fromJson({
        'thread': {
          'tid': 1,
          'content_html': '<img src="https://cdn.test/a.jpg"><img src=\'https://cdn.test/b.png\'>',
        },
        'posts': [
          {'pid': 2, 'content_html': '<IMG SRC="https://cdn.test/a.jpg"><img src="non-http.png">'},
        ],
        'attachments': [
          {'id': 9, 'url': 'https://cdn.test/c.gif'},
        ],
      });
      final urls = extractImageUrls(detail);
      expect(urls.length, 3);
      expect(urls, contains('https://cdn.test/a.jpg'));
      expect(urls, contains('https://cdn.test/b.png'));
      expect(urls, contains('https://cdn.test/c.gif'));
    });
  });

  group('预下载页面与交互', () {
    testWidgets('一级页面默认显示关闭开关与细节设置入口，点击文字进入二级页',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: GoRouter(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) =>
                      const Scaffold(body: PreDownloadSettingsTile()),
                ),
                GoRoute(
                  path: '/predownload-settings',
                  builder: (_, _) => const PreDownloadSettingsScreen(),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('预下载'), findsOneWidget);
      expect(find.text('点击进入细节设置'), findsOneWidget);
      final switchWidget = tester.widget<Switch>(find.byType(Switch));
      expect(switchWidget.value, isFalse);

      await tester.tap(find.text('预下载'));
      await tester.pumpAndSettle();
      expect(find.byType(PreDownloadSettingsScreen), findsOneWidget);
    });

    testWidgets('二级页面含细则开关联动、1~16 线程拖动条与功能说明',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: PreDownloadSettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('帖子预下载'), findsOneWidget);
      expect(find.text('图片预下载'), findsOneWidget);
      expect(find.text('预下载线程'), findsOneWidget);
      expect(find.text('功能说明'), findsOneWidget);
      expect(find.textContaining('工作原理'), findsOneWidget);
      expect(find.text('1 线程'), findsOneWidget);

      final switches = find.byType(SwitchListTile);
      expect(tester.widget<SwitchListTile>(switches.at(0)).value, isTrue);
      expect(tester.widget<SwitchListTile>(switches.at(1)).value, isFalse);

      // 打开图片预下载 -> 帖子预下载自动打开。
      await tester.tap(switches.at(1));
      await tester.pumpAndSettle();
      expect(container.read(preDownloadProvider).imageEnabled, isTrue);
      expect(container.read(preDownloadProvider).threadEnabled, isTrue);

      // 关闭帖子预下载 -> 图片预下载连带关闭。
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();
      expect(container.read(preDownloadProvider).threadEnabled, isFalse);
      expect(container.read(preDownloadProvider).imageEnabled, isFalse);

      // 只打开帖子预下载 -> 图片仍关闭。
      await tester.tap(switches.at(0));
      await tester.pumpAndSettle();
      expect(container.read(preDownloadProvider).threadEnabled, isTrue);
      expect(container.read(preDownloadProvider).imageEnabled, isFalse);

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.min, 1);
      expect(slider.max, 16);
      expect(slider.divisions, 15);

      slider.onChanged?.call(16);
      await tester.pump();
      slider.onChangeEnd?.call(16);
      await tester.pumpAndSettle();
      expect(container.read(preDownloadProvider).concurrency, 16);
      expect(find.text('16 线程'), findsOneWidget);

      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      final stored = PreDownloadState.fromRaw(
        prefs!.getString(preDownloadSettingsPrefsKey),
      );
      expect(stored.concurrency, 16);
      expect(stored.threadEnabled, isTrue);
      expect(stored.imageEnabled, isFalse);
    });

    testWidgets('一级总开关持久化并联动启用全部功能', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
              home: Scaffold(body: PreDownloadSettingsTile())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      final state = container.read(preDownloadProvider);
      expect(state.enabled, isTrue);
      expect(state.threadEnabled, isTrue);
      expect(state.imageEnabled, isTrue);
    });
  });
}
