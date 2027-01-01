import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/config/theme.dart';
import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/router/app_router.dart';
import 'package:bbs_discuzx/state/auth_controller.dart';
import 'package:bbs_discuzx/ui/screens/forum_screen.dart';
import 'package:bbs_discuzx/ui/screens/forum_submenu_screen.dart';

class _GuestAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(initializing: false);

  @override
  Future<void> restore() async {}
}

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

/// 模拟后端「平铺子版块 + 容器自带 subforums」的返回结构。
class _StaticRepo extends AppRepository {
  _StaticRepo(this.groups) : super(ApiClient()..httpClientAdapter = _OfflineAdapter());

  final List<ForumGroup> groups;

  @override
  Future<List<ForumGroup>> tree() async => groups;

  @override
  Future<SiteInfo> site() async => const SiteInfo();

  @override
  Future<int> notifyUnread() async => 0;

  @override
  Future<Forum> forumDetail(int fid) async =>
      Forum(fid: fid, name: '中国北京', canAccess: true);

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
}

List<ForumGroup> _sampleGroups() {
  final geographic = [
    const Forum(fid: 11, name: '中国北京', parentFid: 10, threads: 3, posts: 30),
    const Forum(fid: 12, name: '美国', parentFid: 10, threads: 5, posts: 50),
  ];
  final container = Forum(
    fid: 10,
    name: '交友地图',
    parentFid: 0,
    isContainer: true,
    threads: 8,
    posts: 80,
    subforums: geographic,
  );
  return [
    ForumGroup(
      id: 1,
      name: '交友区',
      forums: [
        container,
        const Forum(fid: 20, name: '小说', parentFid: 0, threads: 9, posts: 90),
        ...geographic,
      ],
    ),
  ];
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
  Directory? tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('bbs_forum_dir_');
    Utils.instance.clearMeta();
    await Utils.instance.init(rootOverride: tempDir);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('nestForumGroups 归并平铺与嵌套子版块，只留顶层入口', () {
    final nested = nestForumGroups(_sampleGroups());
    expect(nested.single.forums.length, 2);
    expect(nested.single.forums.map((f) => f.fid), [10, 20]);
    expect(nested.single.forums.first.subforums.map((f) => f.fid), [11, 12]);
    expect(nested.single.forums.first.subforums.first.name, '中国北京');
  });

  Future<GoRouter> pumpApp(WidgetTester tester, _StaticRepo repo) async {
    final tick = ValueNotifier<int>(0);
    addTearDown(tick.dispose);
    late GoRouter router;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_GuestAuth.new),
          repositoryProvider.overrideWithValue(repo),
        ],
        child: _RouterHost(refresh: tick, onRouter: (r) => router = r),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('二级菜单进入子版块，长按收藏保存到本地并出现在「我的收藏」',
      (tester) async {
    final router = await pumpApp(tester, _StaticRepo(_sampleGroups()));
    router.go('/forums');
    await tester.pumpAndSettle();

    expect(find.text('交友地图'), findsOneWidget);
    expect(find.text('小说'), findsOneWidget);
    expect(find.text('中国北京'), findsNothing);
    expect(find.text('2 个子版块'), findsOneWidget);
    expect(find.descendant(of: find.byType(TabBar), matching: find.text('最新')),
        findsNothing);

    // 点击容器版块进入二级菜单，子版块才出现。
    await tester.tap(find.text('交友地图'));
    await tester.pumpAndSettle();
    expect(find.byType(ForumSubmenuScreen), findsOneWidget);
    expect(find.text('中国北京'), findsOneWidget);
    expect(find.text('美国'), findsOneWidget);

    // 长按子版块加入收藏。
    await tester.longPress(find.text('中国北京'));
    await tester.pumpAndSettle();
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getStringList('bbs_favorite_forums'), hasLength(1));

    // 从二级菜单点击进入版块详情页（GoRouter 路由栈正常替换菜单）。
    await tester.tap(find.text('中国北京'));
    await tester.pumpAndSettle();
    expect(find.byType(ForumScreen), findsOneWidget);

    // 返回目录并切到「我的收藏」。
    router.go('/forums');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('我的收藏')));
    await tester.pumpAndSettle();
    expect(find.text('中国北京'), findsOneWidget);

    // 在收藏页长按取消收藏。
    await tester.longPress(find.text('中国北京'));
    await tester.pumpAndSettle();
    expect(find.text('暂无收藏 · 在「版块」长按版块即可加入'), findsOneWidget);
    final prefsAfter = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefsAfter!.getStringList('bbs_favorite_forums'), isEmpty);
  });
}
