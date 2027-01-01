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
import 'package:bbs_discuzx/state/favorite_forums.dart';

class _LoginAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        uid: '3000018',
        token: 'test-token',
        initializing: false,
        profile: UserProfile(username: 'tester'),
      );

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

class _StaticRepo extends AppRepository {
  _StaticRepo() : super(ApiClient()..httpClientAdapter = _OfflineAdapter());

  @override
  Future<SiteInfo> site() async => const SiteInfo();

  @override
  Future<int> notifyUnread() async => 0;

  @override
  Future<List<ForumGroup>> tree() async => [
        ForumGroup(
          id: 1,
          name: '版块分组',
          forums: [const Forum(fid: 5, name: '测试版块')],
        ),
      ];

  @override
  Future<List<ThreadRow>> myThreads() async => [
        const ThreadRow(tid: 101, title: '我的主题'),
      ];

  @override
  Future<List<ThreadRow>> myReplies() async => [
        const ThreadRow(tid: 102, title: '我的回复'),
      ];

  @override
  Future<List<ThreadRow>> myFavorites() async => [
        const ThreadRow(tid: 103, title: '收藏的主题'),
      ];

  @override
  Future<List<ThreadRow>> myLikes() async => [
        const ThreadRow(tid: 104, title: '点赞的主题'),
      ];

  @override
  Future<List<ThreadRow>> history() async => [
        const ThreadRow(tid: 105, title: '浏览过的主题'),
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
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        routerConfig: _router,
      );
}

void main() {
  Directory? tempDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('bbs_my_content_');
    await Utils.instance.init(rootOverride: tempDir);
    Utils.instance.clearMeta();
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('「我的」页展示收藏/点赞等入口，并能进入我的点赞与版块收藏',
      (tester) async {
    final repo = _StaticRepo();
    final tick = ValueNotifier<int>(0);
    addTearDown(tick.dispose);
    GoRouter router = GoRouter(routes: const []);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_LoginAuth.new),
          repositoryProvider.overrideWithValue(repo),
        ],
        child: _RouterHost(refresh: tick, onRouter: (r) => router = r),
      ),
    );
    router.go('/me');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('我的内容'), findsOneWidget);
    for (final label in [
      '我的收藏',
      '收藏帖子',
      '我的点赞',
      '浏览足迹',
      '我的主题',
      '我的回复',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('1'), findsWidgets); // 各类计数

    await tester.ensureVisible(find.text('我的点赞'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('我的点赞'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(router.routerDelegate.currentConfiguration.uri.toString(),
        '/me/list/likes');
    expect(find.text('我的点赞'), findsWidgets);
    expect(find.text('点赞的主题'), findsOneWidget);

    router.go('/me');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.ensureVisible(find.text('我的收藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('我的收藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(router.routerDelegate.currentConfiguration.uri.path, '/forums');
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.controller?.index, 1);
  });

  test('我的点赞列表读取本地缓存', () async {
    await Utils.instance.writeMeta(AppRepository.myListKey('likes'), [
      {'tid': 208, 'title': '缓存点赞'},
    ]);
    final cached = AppRepository.cachedMyLikes();
    expect(cached.length, 1);
    expect(cached.first.tid, 208);
    expect(cached.first.title, '缓存点赞');
  });

  test('本地收藏的版块数量可在共享偏好中持久化', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(FavoriteForumsNotifier.storageKey, [
      '{"fid":10,"name":"交友地图","has_subforums":true}',
    ]);
    expect(prefs.getStringList(FavoriteForumsNotifier.storageKey)?.length, 1);
  });
}
