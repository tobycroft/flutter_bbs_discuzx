import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/state/auth_controller.dart';
import 'package:bbs_discuzx/state/site_controller.dart';
import 'package:bbs_discuzx/ui/screens/login_screen.dart';
import 'package:bbs_discuzx/ui/screens/register_screen.dart';

class _IdleAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(initializing: false);

  @override
  Future<void> restore() async {}
}

class _OpenSite extends SiteNotifier {
  @override
  SiteState build() => const SiteState();

  @override
  Future<void> loadSite() async {}
}

void main() {
  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_IdleAuth.new),
          siteProvider.overrideWith(_OpenSite.new),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('登录页初始不展示 Turnstile，点击登录按钮后才弹出人机验证',
      (tester) async {
    await pumpScreen(tester, const LoginScreen());
    expect(find.text('请完成人机验证后登录'), findsNothing);
    expect(find.text('人机验证'), findsNothing);

    // 未填账号密码时只提示，不触发验证弹窗。
    await tester.tap(find.text('登 录'));
    await tester.pumpAndSettle();
    expect(find.text('人机验证'), findsNothing);

    await tester.enterText(
        find.widgetWithText(TextField, '用户名'), 'tester');
    await tester.enterText(
        find.widgetWithText(TextField, '密码'), 'secret');
    await tester.tap(find.text('登 录'));
    await tester.pumpAndSettle();

    expect(find.text('人机验证'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('人机验证'), findsNothing);
  });

  testWidgets('注册页初始不展示 Turnstile，点击注册按钮后才弹出人机验证',
      (tester) async {
    await pumpScreen(tester, const RegisterScreen());
    expect(find.text('人机验证'), findsNothing);

    await tester.enterText(
        find.widgetWithText(TextField, '用户名（3~20 字符）'), 'tester');
    await tester.enterText(
        find.widgetWithText(TextField, '密码（至少 6 位）'), 'secret123');
    await tester.tap(find.text('注 册'));
    await tester.pumpAndSettle();

    expect(find.text('人机验证'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('人机验证'), findsNothing);
  });
}
