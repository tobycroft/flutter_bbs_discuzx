import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/router/app_router.dart';
import 'package:bbs_discuzx/state/auth_controller.dart';
import 'package:bbs_discuzx/ui/screens/proxy_screen.dart';
import 'package:bbs_discuzx/ui/screens/system_info_screen.dart';
import 'package:bbs_discuzx/ui/widgets/common.dart';

class _GuestAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(initializing: false);

  @override
  Future<void> restore() async {}
}

class _AdminAuth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        uid: '1',
        token: 'token',
        profile: UserProfile.fromJson({
          'uid': 1,
          'username': '管理员',
          'is_admin': true,
          'is_super_admin': true,
          'can_manage_reports': true,
        }),
        initializing: false,
      );

  @override
  Future<void> restore() async {}
}

/// 测试中不触达真实后端，未覆写的接口直接返回 500。
class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        '{"code":500,"echo":"offline"}',
        500,
        headers: {'content-type': ['application/json']},
      );

  @override
  void close({bool force = false}) {}
}

class _FakeRepo extends AppRepository {
  _FakeRepo()
      : super(ApiClient()..httpClientAdapter = _OfflineAdapter());

  @override
  Future<SiteInfo> site() async => const SiteInfo(siteName: '测试社区');

  @override
  Future<List<BannerItem>> dashboardImages() async => const [];

  @override
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) async =>
      const ThreadPage();

  @override
  Future<List<ForumGroup>> tree() async => const [];

  @override
  Future<List<ThreadRow>> dashboardThreads() async => const [];

  @override
  Future<List<ThreadRow>> dashboardReplies() async => const [];

  @override
  Future<List<ThreadRow>> dashboardHot() async => const [];

  @override
  Future<int> notifyUnread() async => 0;

  @override
  Future<CaptchaData> captcha() async => const CaptchaData();

  @override
  Future<Forum> forumDetail(int fid) async =>
      Forum(fid: fid, name: '测试版块', canAccess: true);

  @override
  Future<ThreadPage> forumThreads(
    int fid, {
    String order = 'lastpost',
    String cursor = '',
    int beforeTid = 0,
    int typeid = 0,
    int digest = 0,
    int limit = 20,
  }) async =>
      const ThreadPage();

  @override
  Future<SearchResult> searchAll(
    String keyword, {
    int fid = 0,
    int beforeTid = 0,
    int limit = 20,
    String turnstileToken = '',
  }) async =>
      SearchResult(
        list: [
          ThreadRow.fromJson({'tid': 7, 'title': '搜索结果主题'}),
        ],
      );
}

class _RouterHost extends ConsumerStatefulWidget {
  const _RouterHost({required this.refresh, required this.onRouter});

  final Listenable refresh;
  final ValueChanged<GoRouter> onRouter;

  @override
  ConsumerState<_RouterHost> createState() => _RouterHostState();
}

class _RouterHostState extends ConsumerState<_RouterHost> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(ref, widget.refresh);
    widget.onRouter(_router);
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        routerConfig: _router,
        theme: AppTheme.light(),
      );
}

void main() {
  late GoRouter router;
  late ValueNotifier<int> tick;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tick = ValueNotifier<int>(0);
    router = GoRouter(routes: const []);
  });

  tearDown(() {
    tick.dispose();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    AuthNotifier Function() auth = _GuestAuth.new,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(auth),
          repositoryProvider.overrideWithValue(_FakeRepo()),
        ],
        child: _RouterHost(refresh: tick, onRouter: (r) => router = r),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('从通知触发的登录是可返回的独立页面，返回后回到来源页', (tester) async {
    await pumpApp(tester);
    expect(find.text('新贴'), findsOneWidget);

    await tester.tap(find.text('通知'));
    await tester.pumpAndSettle();

    expect(find.text('登录社区'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(router.canPop(), isTrue);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('登录社区'), findsNothing);
    expect(find.text('新贴'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.uri.toString(), '/');
  });

  testWidgets('首页登录与注册页都带返回按钮并可逐层返回', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    expect(find.text('登录社区'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.text('立即注册'));
    await tester.pumpAndSettle();
    expect(find.text('注册新账号'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('登录社区'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('新贴'), findsOneWidget);
  });

  testWidgets('游客可以直接查看版块目录与版块详情', (tester) async {
    await pumpApp(tester);
    router.go('/forums');
    await tester.pumpAndSettle();
    expect(find.text('版块'), findsWidgets);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('版块')), findsOneWidget);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('我的收藏')), findsOneWidget);
    expect(find.text('登录社区'), findsNothing);

    router.go('/forum/3');
    await tester.pumpAndSettle();
    expect(find.text('测试版块'), findsWidgets);
    expect(find.text('登录社区'), findsNothing);
  });

  testWidgets('头像进入我的与管理入口带返回键且不重复底部栏', (tester) async {
    await pumpApp(tester, auth: _AdminAuth.new);
    await tester.tap(find.byType(Avatar).first);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('我的'), findsWidgets);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('新贴'), findsOneWidget);

    await tester.tap(find.byTooltip('管理后台'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('管理后台'), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('新贴'), findsOneWidget);
  });

  testWidgets('游客可以直接进入我的页并进入代理二级页配置 HTTP/SOCKS5', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.uri.toString(), '/me');
    expect(find.text('未登录'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    expect(find.text('登录社区'), findsNothing);
    expect(find.text('网络代理'), findsOneWidget);
    expect(find.text('系统说明'), findsOneWidget);
    expect(find.text('HTTP'), findsNothing);

    // 点击紧凑入口进入代理二级页面。
    await tester.tap(find.text('网络代理'));
    await tester.pumpAndSettle();
    expect(find.byType(ProxyScreen), findsOneWidget);
    expect(find.text('HTTP'), findsOneWidget);
    expect(find.text('SOCKS5'), findsOneWidget);

    // 开关打开但未填写地址时给出校验提示，而不是直接崩溃或跳登录页。
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('请填写有效的代理'), findsOneWidget);
  });

  testWidgets('我的页可查看系统说明中的存储与权限用途', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('系统说明'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统说明'));
    await tester.pumpAndSettle();

    expect(find.byType(SystemInfoScreen), findsOneWidget);
    expect(find.text('存储与缓存'), findsOneWidget);
    expect(find.text('权限说明'), findsOneWidget);
    expect(find.text('摄像头'), findsOneWidget);
    expect(find.text('相册（图片/视频）'), findsOneWidget);
    expect(find.text('麦克风'), findsOneWidget);
    expect(find.textContaining('存储（文件与缓存）'), findsOneWidget);
  });

  test('safeRedirect 过滤站外与登录回环', () {
    expect(safeRedirect('/notifications'), '/notifications');
    expect(safeRedirect('/post?fid=3'), '/post?fid=3');
    expect(safeRedirect('/login'), isNull);
    expect(safeRedirect('/register?redirect=/me'), isNull);
    expect(safeRedirect('https://example.com'), isNull);
    expect(safeRedirect('//example.com'), isNull);
  });
}
