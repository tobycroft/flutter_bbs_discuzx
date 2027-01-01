import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/state/site_controller.dart';
import 'package:bbs_discuzx/ui/widgets/content_font_size_tile.dart';

void main() {
  Directory? tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('bbs_font_size_');
    await Utils.instance.init(rootOverride: tempDir);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('正文字号默认值与范围解析', () {
    const state = SiteState();
    expect(state.contentFontSize, defaultContentFontSize);
    expect(state.copyWith(contentFontSize: 20).contentFontSize, 20);

    expect(contentFontSizeFromRaw(18), 18.0);
    expect(contentFontSizeFromRaw('21.5'), 21.5);
    expect(contentFontSizeFromRaw(1), minContentFontSize);
    expect(contentFontSizeFromRaw(99), maxContentFontSize);
    expect(contentFontSizeFromRaw('abc'), isNull);
    expect(contentFontSizeFromRaw(null), isNull);
  });

  testWidgets('正文字号设置持久化并可恢复', (tester) async {
    SharedPreferences.setMockInitialValues({'bbs_content_font_size': 18.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    for (var i = 0;
        i < 5 && container.read(siteProvider).contentFontSize != 18.0;
        i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(container.read(siteProvider).contentFontSize, 18.0);

    await tester.runAsync(
        () => container.read(siteProvider.notifier).setContentFontSize(22));
    expect(container.read(siteProvider).contentFontSize, 22.0);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getDouble('bbs_content_font_size'), 22.0);
  });

  testWidgets('「我的」页正文字号入口可调整并保存', (tester) async {
    SharedPreferences.setMockInitialValues({'bbs_content_font_size': 16.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(body: ContentFontSizeTile()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('正文字号'), findsOneWidget);
    expect(find.textContaining('16 · 帖子正文'), findsOneWidget);

    await tester.tap(find.text('正文字号'));
    await tester.pumpAndSettle();
    expect(find.text('确定'), findsOneWidget);
    expect(find.textContaining('原本极小的富文本字号'), findsOneWidget);

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(22.0);
    await tester.pump();
    expect(find.text('当前：22（默认 15）'), findsOneWidget);

    await tester.tap(find.text('确定'));
    // setContentFontSize 内含真实磁盘缓存写入，需在真实事件循环中完成。
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(container.read(siteProvider).contentFontSize, 22.0);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getDouble('bbs_content_font_size'), 22.0);
  });
}
