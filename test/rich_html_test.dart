import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: RichHtml(html: _discuzPost)),
      ),
    ));
    await tester.pump();

    expect(find.textContaining('论坛正文文字'), findsOneWidget);
    expect(find.byType(AnimatedImage), findsOneWidget);
  });
}
