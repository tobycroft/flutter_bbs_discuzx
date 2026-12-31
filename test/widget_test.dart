import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/ui/widgets/common.dart';

void main() {
  testWidgets('ThreadTile 渲染标题、作者与回复数', (tester) async {
    final thread = ThreadRow.fromJson({
      'tid': 42,
      'title': '测试主题标题',
      'author_name': '测试用户',
      'replies': 12,
      'views': 345,
      'displayorder': 1,
      'lastpost': '2026-12-31 12:00:00',
    });
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ThreadTile(thread: thread)),
      ),
    ));
    expect(find.text('测试主题标题'), findsOneWidget);
    expect(find.text('置顶'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('Avatar 无图片时显示用户名首字', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Avatar(name: 'Admin', radius: 20)),
      ),
    ));
    expect(find.text('A'), findsOneWidget);
  });
}
