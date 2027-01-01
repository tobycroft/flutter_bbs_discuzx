import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/ui/widgets/animated_image.dart';
import 'package:bbs_discuzx/ui/widgets/common.dart';

const _imgUrl =
    'https://attach.tuuz.cc/file/MTc5OTA2NjUyNnwxMDAwMDAwMDQ2fDJhNjQ5ZWVlZTY3ODM1NGY2OTc1NDE2MDNmMjYyNDMx.jpg';

const _discuzPost = '''
<table cellspacing="0" cellpadding="0"><tbody><tr><td class="t_f" id="postmessage_7202818">
<font size="4">论坛正文文字</font><br/>
<ignore_js_op>
<img id="aimg_819687" aid="819687" src="$_imgUrl" zoomfile="$_imgUrl" thumbimg="1" inpost="1"/>
</ignore_js_op>
</td></tr></tbody></table>
''';

List<double?> _textFontSizes(WidgetTester tester) {
  final sizes = <double?>[];
  final richTexts = tester.elementList(
    find.descendant(of: find.byType(RichHtml), matching: find.byType(RichText)),
  );
  for (final element in richTexts) {
    void visit(InlineSpan span) {
      if (span is TextSpan) {
        if (span.text != null && span.text!.trim().isNotEmpty) {
          sizes.add(span.style?.fontSize);
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child);
        }
      }
    }

    visit((element.widget as RichText).text);
  }
  return sizes;
}

void main() {
  test('normalizeHtml 剥离 Discuz 正文外壳但保留普通表格', () {
    final normalized = RichHtml.normalizeHtml(_discuzPost);
    expect(normalized, contains('论坛正文文字'));
    expect(normalized, contains(_imgUrl));
    expect(normalized, isNot(contains('<table')));
    expect(normalized, isNot(contains('<td')));
    expect(normalized, isNot(contains('ignore_js_op')));

    // 无外壳、或正文中的真实数据表格保持原样。
    const plain = '<p>hello</p>';
    expect(RichHtml.normalizeHtml(plain), plain);
    const realTable = '<table><tr><td>1</td></tr></table>';
    expect(RichHtml.normalizeHtml(realTable), realTable);
  });

  test('normalizeHtml 清除硬编码字号但保留颜色与图片属性', () {
    const html = '<font size="1" color="#ff0000">极小字</font>'
        '<span style="font-size: 10px; color: blue;">内联小字</span>'
        '<p style="color: green; font-size: 8px;">段落</p>'
        '<style>p { font-size: 9px; }</style>'
        '<img src="https://example.com/a.png" />';
    final normalized = RichHtml.normalizeHtml(html);
    expect(normalized, isNot(contains('size="1"')));
    expect(normalized, isNot(contains('font-size')));
    expect(normalized, contains('color="#ff0000"'));
    expect(normalized, contains('color: blue'));
    expect(normalized, contains('color: green'));
    expect(normalized, contains('https://example.com/a.png'));
  });

  testWidgets('Discuz 包裹的正文能渲染文字与图片', (tester) async {
    // 预置缓存，避免测试依赖真实网络。
    final dir = Directory.systemTemp.createTempSync('bbs_rich_html_');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await Utils.instance.init(rootOverride: dir);
    final key = Utils.cacheKey(_imgUrl);
    // 1x1 透明 PNG，满足 isSupportedImage 魔数校验。
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';
    File('${dir.path}/images/$key.bbs').writeAsBytesSync(
      Utils.encodeCacheBytes(base64Decode(png)),
    );

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: RichHtml(html: _discuzPost)),
        ),
      ),
    ));
    await tester.pump();

    expect(find.textContaining('论坛正文文字'), findsOneWidget);
    expect(find.byType(AnimatedImage), findsOneWidget);
  });

  testWidgets('设定字号覆盖富文本内 font size 与内联 font-size 小字', (tester) async {
    const html = '<font size="1">极小字</font>'
        '<span style="font-size: 10px; color: #888;">内联小字</span>'
        '<p>普通文字</p>';
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(body: RichHtml(html: html, fontSize: 22)),
      ),
    ));
    await tester.pump();

    final sizes = _textFontSizes(tester);
    expect(sizes, isNotEmpty);
    expect(
      sizes.every((size) => size == 22),
      isTrue,
      reason: '富文本中所有正文应按设定字号 22 渲染，实际为 $sizes',
    );
  });
}
