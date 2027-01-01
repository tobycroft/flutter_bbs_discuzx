import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/core/api_error.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/ui/widgets/common.dart';

void main() {
  test('Forum 解析 view_scope 与 view_level', () {
    final forum = Forum.fromJson({
      'fid': 3,
      'name': '搜同公告',
      'view_scope': 1,
      'view_level': 1,
    });
    expect(forum.viewScope, 1);
    expect(forum.viewLevel, 1);
  });

  test('ApiException 403 解析版块权限字段', () {
    const error = ApiException(403, '该版块需要 1 级用户才能访问', {
      'view_scope': 1,
      'view_level': 1,
      'fid': 3,
    });
    expect(error.isForumAccessDenied, true);
    expect(error.viewScope, 1);
    expect(error.viewLevel, 1);
  });

  test('未登录时登录优先于等级门槛', () {
    // 即使后端 threaded 接口统一返回「需要 1 级用户」，游客也应先被引导登录。
    const error = ApiException(403, '该版块需要 1 级用户才能访问', {
      'view_scope': 1,
      'view_level': 1,
      'fid': 3,
    });
    final denied = forumAccessDeniedOf(isLogin: false, error: error);
    expect(denied.needLogin, true);
    expect(denied.message, '登录后即可查看该版块');
  });

  test('已登录后才按 User Level 展示等级门槛', () {
    const error = ApiException(403, '该版块需要 3 级用户才能访问', {
      'view_scope': 0,
      'view_level': 3,
      'fid': 3,
    });
    final denied = forumAccessDeniedOf(isLogin: true, error: error);
    expect(denied.needLogin, false);
    expect(denied.message, '该版块需要 3 级用户才能访问');
  });

  testWidgets('未登录权限页显示「登录」「返回」，不显示「重试」', (tester) async {
    var loginTaps = 0;
    var backTaps = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AccessDeniedView(
              message: '登录后即可查看该版块',
              needLogin: true,
              onLogin: () => loginTaps++,
              onRetry: () {},
              onBack: () => backTaps++,
            ),
          ),
        ),
      ),
    );
    expect(find.text('登录后即可查看该版块'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('返回'), findsOneWidget);
    expect(find.text('重试'), findsNothing);

    await tester.tap(find.text('登录'));
    await tester.tap(find.text('返回'));
    expect(loginTaps, 1);
    expect(backTaps, 1);
  });

  testWidgets('已登录等级不足页显示「重试」「返回」，不显示「登录」', (tester) async {
    var retryTaps = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AccessDeniedView(
              message: '该版块需要 3 级用户才能访问',
              needLogin: false,
              onLogin: () {},
              onRetry: () => retryTaps++,
              onBack: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('该版块需要 3 级用户才能访问'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('返回'), findsOneWidget);
    expect(find.text('登录'), findsNothing);

    await tester.tap(find.text('重试'));
    expect(retryTaps, 1);
  });
}
