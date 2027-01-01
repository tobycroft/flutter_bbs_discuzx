import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/data/models.dart';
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

class _StaticSite extends SiteNotifier {
  final SiteState initial;

  _StaticSite(this.initial);

  @override
  SiteState build() => initial;

  @override
  Future<void> loadSite() async {}
}

void main() {
  test('SiteInfo 解析注册/登录开关，旧缓存缺字段按开启处理', () {
    final closed = SiteInfo.fromJson({
      'registration_enabled': '0',
      'login_enabled': '0',
    });
    expect(closed.registrationEnabled, isFalse);
    expect(closed.loginEnabled, isFalse);

    final open = SiteInfo.fromJson({
      'registration_enabled': '1',
      'login_enabled': '1',
    });
    expect(open.registrationEnabled, isTrue);
    expect(open.loginEnabled, isTrue);

    final legacy = SiteInfo.fromJson({'site_name': '旧缓存'});
    expect(legacy.registrationEnabled, isTrue);
    expect(legacy.loginEnabled, isTrue);
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    required bool registrationEnabled,
    required bool loginEnabled,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_IdleAuth.new),
          siteProvider.overrideWith(() => _StaticSite(SiteState(
                info: SiteInfo(
                  registrationEnabled: registrationEnabled,
                  loginEnabled: loginEnabled,
                ),
              ))),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('登录关闭时登录页进页即提示，注册关闭时不显示注册入口', (tester) async {
    await pumpScreen(
      tester,
      const LoginScreen(),
      registrationEnabled: false,
      loginEnabled: false,
    );
    expect(find.text('登录已关闭，仅管理员可登录。'), findsOneWidget);
    expect(find.text('注册已关闭'), findsOneWidget);
    expect(find.text('立即注册'), findsNothing);
    // 管理员仍可登录，保留登录表单。
    expect(find.text('登 录'), findsOneWidget);
  });

  testWidgets('注册关闭时注册页直接展示关闭提示并隐藏表单', (tester) async {
    await pumpScreen(
      tester,
      const RegisterScreen(),
      registrationEnabled: false,
      loginEnabled: false,
    );
    expect(find.text('注册已关闭'), findsOneWidget);
    expect(find.text('当前站点未开放注册，请联系管理员。'), findsOneWidget);
    expect(find.text('返回登录'), findsOneWidget);
    expect(find.text('注 册'), findsNothing);
    expect(find.text('用户名（3~20 字符）'), findsNothing);
  });

  testWidgets('注册与登录开放时正常展示表单与入口', (tester) async {
    await pumpScreen(
      tester,
      const LoginScreen(),
      registrationEnabled: true,
      loginEnabled: true,
    );
    expect(find.text('登录已关闭，仅管理员可登录。'), findsNothing);
    expect(find.text('立即注册'), findsOneWidget);

    await pumpScreen(
      tester,
      const RegisterScreen(),
      registrationEnabled: true,
      loginEnabled: true,
    );
    expect(find.text('注册已关闭'), findsNothing);
    expect(find.text('注 册'), findsOneWidget);
  });
}
