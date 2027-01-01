import 'dart:async';
import 'dart:convert';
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
import 'package:bbs_discuzx/core/format.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/router/app_router.dart';
import 'package:bbs_discuzx/state/auth_controller.dart';
import 'package:bbs_discuzx/ui/widgets/common.dart';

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

/// 用 Completer 控制每个接口的返回时机，验证缓存优先与回填替换。
class _GatedRepo extends AppRepository {
  _GatedRepo() : super(ApiClient()..httpClientAdapter = _OfflineAdapter());

  final Map<String, int> calls = {};
  final Map<String, Completer<dynamic>> gates = {};

  Completer<dynamic> _gate(String key) {
    calls[key] = (calls[key] ?? 0) + 1;
    return gates.putIfAbsent(key, () => Completer<dynamic>());
  }

  void complete(String key, Object value) {
    if (!gates.containsKey(key)) _gate(key);
    gates[key]!.complete(value);
  }

  @override
  Future<SiteInfo> site() async => const SiteInfo(siteName: '测试社区');

  @override
  Future<int> notifyUnread() async => 0;

  @override
  Future<List<BannerItem>> dashboardImages() =>
      _gate('images').future.then((v) => asList(v).map(BannerItem.fromJson).toList());

  @override
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) =>
      _gate('latest').future.then((v) => ThreadPage.fromJson(v));

  @override
  Future<List<ForumGroup>> tree() =>
      _gate('tree').future.then((v) => forumGroupsFromJson(asList(v)));

  @override
  Future<List<ThreadRow>> dashboardThreads() =>
      _gate('dashboard_threads').future.then((v) => asList(v).map(ThreadRow.fromJson).toList());

  @override
  Future<List<ThreadRow>> dashboardReplies() async => const [];

  @override
  Future<List<ThreadRow>> dashboardHot() async => const [];
}

/// 可控 HTTP 适配器，用于验证真实 AppRepository 的并发去重与缓存写入。
class _DelayedAdapter implements HttpClientAdapter {
  final Map<String, int> calls = {};
  final Map<String, Completer<String>> gates = {};

  String _key(RequestOptions options) {
    final uri = Uri.tryParse(options.path);
    final path = (uri != null && uri.hasScheme) ? uri.path : options.path;
    return path.replaceFirst(RegExp(r'^/api'), '');
  }

  Completer<String> _gate(String key) {
    calls[key] = (calls[key] ?? 0) + 1;
    return gates.putIfAbsent(key, () => Completer<String>());
  }

  void complete(String key, Object data) {
    if (!gates.containsKey(key)) _gate(key);
    gates[key]!.complete(jsonEncode({'code': 0, 'data': data, 'echo': 'ok'}));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        await _gate(_key(options)).future,
        200,
        headers: {'content-type': ['application/json']},
      );

  @override
  void close({bool force = false}) {}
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
  late Directory tempCache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempCache = Directory.systemTemp.createTempSync('bbs_cache_test');
    Utils.instance.clearMeta();
    await Utils.instance.init(rootOverride: tempCache);
    tick = ValueNotifier<int>(0);
    router = GoRouter(routes: const []);
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempCache.deleteSync(recursive: true);
    } catch (_) {}
    tick.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, AppRepository repo) async {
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
  }

  /// testWidgets 运行在 FakeAsync 中，真实磁盘 IO 需通过 runAsync 执行。
  Future<void> seedMeta(WidgetTester tester, String key, Object value) =>
      tester.runAsync(() => Utils.instance.writeMeta(key, value));

  testWidgets('首页与版块目录首帧展示上次缓存，刷新期间显示数据更新中，回填后替换',
      (tester) async {
    final repo = _GatedRepo();
    await seedMeta(tester, 'banners', [
      {'tid': 1, 'title': '缓存轮播', 'url': ''},
    ]);
    await seedMeta(tester, 'latest_threads_20', {
      'list': [
        {'tid': 11, 'title': '缓存新贴'},
      ],
      'has_more': false,
    });
    await seedMeta(tester, 'forum_tree', [
      {
        'id': 1,
        'name': '缓存分类',
        'forums': [
          {'fid': 2, 'name': '缓存版块', 'can_access': true},
        ],
      },
    ]);
    await seedMeta(tester, 'dashboard_threads', [
      {'tid': 12, 'title': '缓存目录主题'},
    ]);

    await pumpApp(tester, repo);

    // 首帧无需等待网络即可看到缓存内容与顶部更新提示。
    expect(find.text('缓存新贴'), findsOneWidget);
    expect(find.text('数据更新中'), findsOneWidget);
    expect(find.byType(LoadingView), findsNothing);

    repo.complete('images', [
      {'tid': 1, 'title': '最新轮播', 'url': ''},
    ]);
    repo.complete('latest', {
      'list': [
        {'tid': 22, 'title': '最新新贴'},
      ],
      'has_more': false,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('最新新贴'), findsOneWidget);
    expect(find.text('缓存新贴'), findsNothing);
    expect(find.text('数据更新中'), findsNothing);

    // 进入版块目录同样先显示缓存的版块树与标签内容。
    // 更新提示条含持续动画，统一使用确定次数的 pump 而非 pumpAndSettle。
    router.go('/forums');
    await tester.pump();
    expect(find.text('缓存版块'), findsOneWidget);
    expect(find.text('数据更新中'), findsOneWidget);
    // 切到「最新」标签，确认标签列表也先显示缓存内容。
    await tester.tap(find.text('最新'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('缓存目录主题'), findsOneWidget);

    repo.complete('tree', [
      {
        'id': 1,
        'name': '最新分类',
        'forums': [
          {'fid': 2, 'name': '最新版块', 'can_access': true},
        ],
      },
    ]);
    repo.complete('dashboard_threads', [
      {'tid': 23, 'title': '最新目录主题'},
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('最新目录主题'), findsOneWidget);
    expect(find.text('缓存目录主题'), findsNothing);
    expect(find.text('数据更新中'), findsNothing);
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('版块')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('最新版块'), findsOneWidget);
    expect(find.text('缓存版块'), findsNothing);
  });

  test('启动预取并发请求首页与板块，且与页面首刷共享同一请求', () async {
    final adapter = _DelayedAdapter();
    final repo = AppRepository(ApiClient()..httpClientAdapter = adapter);
    final prefetch = AppRepository.prefetchHomeAndForums(repo);
    // 页面首刷同时发起同路径请求。
    final pageLoads = Future.wait([
      repo.latestThreads(limit: 20),
      repo.tree(),
      repo.dashboardThreads(),
      repo.dashboardReplies(),
      repo.dashboardHot(),
      repo.dashboardImages(),
    ]);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    const paths = [
      '/forum/site',
      '/forum/dashboard/images',
      '/forum/latest-threads',
      '/forum/tree',
      '/forum/dashboard/threads',
      '/forum/dashboard/replies',
      '/forum/dashboard/hot',
    ];
    for (final path in paths) {
      expect(adapter.calls[path], 1, reason: '$path 应只发一次且并发启动');
    }

    adapter
      ..complete('/forum/site', {'site_name': '测试社区'})
      ..complete('/forum/dashboard/images', const [])
      ..complete('/forum/latest-threads', {'list': [], 'has_more': false})
      ..complete('/forum/tree', const [])
      ..complete('/forum/dashboard/threads', const [])
      ..complete('/forum/dashboard/replies', const [])
      ..complete('/forum/dashboard/hot', const []);
    await Future.wait([prefetch, pageLoads]);

    for (final path in paths) {
      expect(adapter.calls[path], 1, reason: '$path 不应重复请求');
    }
    // 预取写入元数据缓存，供下一次进入首帧读取。
    expect(AppRepository.cachedLatestThreads(), isNotNull);
    expect(AppRepository.cachedDashboardThreads(), isEmpty);
    expect(AppRepository.cachedSite()?.siteName, '测试社区');
  });

  test('首页与板块缓存解码器可读取已持久化的列表', () async {
    await Utils.instance.writeMeta('latest_threads_20', {
      'list': [
        {'tid': 9, 'title': '缓存标题'},
      ],
      'has_more': true,
    });
    await Utils.instance.writeMeta('dashboard_replies', [
      {'tid': 10, 'title': '回复主题'},
    ]);
    await Utils.instance.writeMeta('dashboard_hot', [
      {'tid': 11, 'title': '热门主题'},
    ]);
    await Utils.instance.writeMeta('forum_threads_3_lastpost_0_0', {
      'list': [
        {'tid': 12, 'title': '版块主题'},
      ],
      'has_more': false,
    });

    expect(AppRepository.cachedLatestThreads()?.list.single.title, '缓存标题');
    expect(AppRepository.cachedLatestThreads()?.hasMore, isTrue);
    expect(AppRepository.cachedDashboardReplies().single.title, '回复主题');
    expect(AppRepository.cachedDashboardHot().single.title, '热门主题');
    expect(AppRepository.cachedForumThreads(3)?.list.single.title, '版块主题');
  });

  test('冷启动重新载入数组型元数据缓存（版块树/轮播/看板列表）', () async {
    await Utils.instance.writeMeta('forum_tree', [
      {
        'id': 1,
        'name': '分类',
        'forums': [
          {
            'fid': 2,
            'name': '版块',
            'can_access': true,
            'access_state': 'ok',
          },
        ],
      },
    ]);
    await Utils.instance.writeMeta('banners', [
      {'tid': 1, 'title': '轮播', 'url': ''},
    ]);
    await Utils.instance.writeMeta('dashboard_threads', [
      {'tid': 3, 'title': '最新主题'},
    ]);

    // 模拟冷启动：清空内存元数据后从磁盘预加载。
    Utils.instance.clearMeta();
    await Utils.instance.init(rootOverride: tempCache);

    expect(AppRepository.cachedTree().single.forums.single.name, '版块');
    expect(AppRepository.cachedDashboardImages().single.title, '轮播');
    expect(AppRepository.cachedDashboardThreads().single.title, '最新主题');
  });
}
