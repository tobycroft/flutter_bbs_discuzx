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

/// 可控 HTTP 适配器：按路径返回预设响应，或统一模拟断网。
class _MapAdapter implements HttpClientAdapter {
  _MapAdapter({this.responses = const {}, this.offline = false});

  final Map<String, Object> responses;
  final bool offline;
  final Map<String, int> calls = {};

  String _path(RequestOptions options) =>
      Uri.parse(options.path).path.replaceFirst(RegExp(r'^/api'), '');

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = _path(options);
    calls[path] = (calls[path] ?? 0) + 1;
    if (offline || !responses.containsKey(path)) {
      return ResponseBody.fromString(
        '{"code":500,"echo":"offline"}',
        500,
        headers: {'content-type': ['application/json']},
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'code': 0, 'data': responses[path], 'echo': 'ok'}),
      200,
      headers: {'content-type': ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 用 Completer 控制后台刷新的返回时机，验证「先缓存、后静默回填」。
class _GatedRepo extends AppRepository {
  _GatedRepo() : super(ApiClient()..httpClientAdapter = _MapAdapter());

  final Completer<ThreadDetail> detailGate = Completer<ThreadDetail>();
  int detailCalls = 0;

  @override
  Future<SiteInfo> site() async => const SiteInfo();

  @override
  Future<int> notifyUnread() async => 0;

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
  Future<ThreadDetail> threadDetail(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) async {
    detailCalls++;
    return detailGate.future;
  }

  @override
  Future<Map<String, dynamic>> threadPermission(int tid) async =>
      const {'can_moderate': false};

  @override
  Future<Map<int, UserCard>> userCards(List<int> uids) async => const {};

  @override
  Future<bool> likeStatus(int tid) async => false;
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

Map<String, dynamic> _detailJson(String title, String postHtml) => {
      'thread': {
        'tid': 42,
        'fid': 3,
        'title': title,
        'author': '楼主',
        'author_uid': 10,
        'content_html': '<p>主贴正文</p>',
        'views': 100,
        'replies': 1,
      },
      'posts': [
        {
          'pid': 100,
          'position': 1,
          'author_uid': 10,
          'author_name': '楼主',
          'content_html': postHtml,
        },
      ],
      'attachments': const [],
      'total': 1,
      'page': 1,
      'pageCount': 1,
    };

void main() {
  late Directory tempCache;
  late GoRouter router;
  late ValueNotifier<int> tick;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.currentUid = '';
    tempCache = Directory.systemTemp.createTempSync('bbs_thread_cache_test');
    Utils.instance.clearMeta();
    await Utils.instance.init(rootOverride: tempCache);
    tick = ValueNotifier<int>(0);
    router = GoRouter(routes: const []);
  });

  tearDown(() {
    ApiClient.currentUid = '';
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

  group('仓库层帖子缓存', () {
    test('threadDetail 基础于接口返回缓存主贴与楼层，断网时自动回退', () async {
      final adapter = _MapAdapter(responses: {
        '/thread/42': _detailJson('接口主贴', '<p>接口楼层</p>'),
      });
      final repo = AppRepository(ApiClient()..httpClientAdapter = adapter);

      final detail = await repo.threadDetail(42);
      expect(detail.info.title, '接口主贴');
      expect(detail.posts.single.contentHtml, '<p>接口楼层</p>');
      expect(adapter.calls['/thread/42'], 1);

      // 冷启动清空内存，仍可从磁盘同步读到帖子详情。
      Utils.instance.clearMeta();
      final cached = AppRepository.cachedThreadDetail(42);
      expect(cached?.info.title, '接口主贴');
      expect(cached?.posts.single.contentHtml, '<p>接口楼层</p>');

      // 断网时仓库直接返回本地缓存而非抛错。
      final offlineRepo = AppRepository(
        ApiClient()..httpClientAdapter = _MapAdapter(offline: true),
      );
      final offline = await offlineRepo.threadDetail(42);
      expect(offline.info.title, '接口主贴');
      expect(offline.posts.single.contentHtml, '<p>接口楼层</p>');
    });

    test('回复与删除使该主题的缓存失效，避免再打开时看到旧楼层', () async {
      final adapter = _MapAdapter(responses: {
        '/thread/42': _detailJson('接口主贴', '<p>接口楼层</p>'),
        '/thread/42/reply': {},
      });
      final repo = AppRepository(ApiClient()..httpClientAdapter = adapter);
      await repo.threadDetail(42);
      expect(AppRepository.cachedThreadDetail(42), isNotNull);

      await repo.replyThread(42, '新回复');
      expect(AppRepository.cachedThreadDetail(42), isNull);

      await repo.threadDetail(42);
      expect(AppRepository.cachedThreadDetail(42), isNotNull);
      await repo.deleteThread(42);
      expect(AppRepository.cachedThreadDetail(42), isNull);
    });

    test('用户卡片、权限、点赞状态与个人列表均按接口返回落盘', () async {
      final adapter = _MapAdapter(responses: {
        '/user/cards/10,11': {
          '10': {'uid': 10, 'username': '楼主', 'group_name': 'VIP'},
          '11': {'uid': 11, 'username': '沙发', 'group_name': '会员'},
        },
        '/thread/42/permission': {'can_moderate': true},
        '/interact/like/status': {'liked': true},
        '/user/threads': [
          {'tid': 42, 'title': '我的主题'},
        ],
      });
      final repo = AppRepository(ApiClient()..httpClientAdapter = adapter);

      expect((await repo.userCards([10, 11]))[11]?.username, '沙发');
      expect(AppRepository.cachedUserCards([10, 11])[10]?.groupName, 'VIP');
      expect((await repo.threadPermission(42))['can_moderate'], isTrue);
      expect(AppRepository.cachedThreadPermission(42)['can_moderate'], isTrue);
      expect(await repo.likeStatus(42), isTrue);
      expect(AppRepository.cachedLikeStatus(42), isTrue);
      expect((await repo.myThreads()).single.title, '我的主题');
      expect(AppRepository.cachedMyThreads().single.title, '我的主题');
    });

    test('登录态缓存隔离：不同账号与游客互不串用，退出只清当前账号', () async {
      await Utils.instance.writeMeta(
        AppRepository.threadDetailKey(42),
        _detailJson('游客帖子', '<p>游客楼层</p>'),
      );
      ApiClient.currentUid = '7';
      await Utils.instance.writeMeta(
        AppRepository.threadDetailKey(42),
        _detailJson('账号7帖子', '<p>账号7楼层</p>'),
      );
      await Utils.instance.writeMeta('site_info', {'site_name': '公共社区'});

      expect(
        AppRepository.cachedThreadDetail(42)?.info.title,
        '账号7帖子',
      );
      expect(AppRepository.scopePrefix(), 'u7_');
      await AppRepository.clearCurrentUserCache();
      expect(AppRepository.cachedThreadDetail(42), isNull);

      ApiClient.currentUid = '';
      expect(AppRepository.scopePrefix(), 'g_');
      expect(AppRepository.cachedThreadDetail(42)?.info.title, '游客帖子');
      expect(AppRepository.cachedSite()?.siteName, '公共社区');
    });
  });

  group('页面缓存优先与静默更新', () {
    testWidgets('打开帖子首帧显示缓存主贴与楼层，后台刷新后静默替换',
        (tester) async {
      final repo = _GatedRepo();
      await tester.runAsync(() => Utils.instance.writeMeta(
            AppRepository.threadDetailKey(42),
            _detailJson('缓存主贴', '<p>缓存楼层</p>'),
          ));

      await pumpApp(tester, repo);
      router.go('/thread/42');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('缓存主贴'), findsWidgets); // 标题栏 + 正文
      expect(find.textContaining('缓存楼层'), findsOneWidget);
      expect(find.byType(LoadingView), findsNothing);
      expect(find.byType(DataUpdatingBanner), findsOneWidget);
      expect(repo.detailCalls, 1);

      repo.detailGate.complete(
        ThreadDetail.fromJson(_detailJson('最新主贴', '<p>最新楼层</p>')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('最新主贴'), findsWidgets);
      expect(find.textContaining('最新楼层'), findsOneWidget);
      expect(find.text('缓存主贴'), findsNothing);
      expect(find.byType(DataUpdatingBanner), findsNothing);
    });

    testWidgets('断网重开已浏览帖子仍可离线回看，不显示整页错误', (tester) async {
      await tester.runAsync(() => Utils.instance.writeMeta(
            AppRepository.threadDetailKey(42),
            _detailJson('离线主贴', '<p>离线楼层</p>'),
          ));
      final offlineRepo = AppRepository(
        ApiClient()..httpClientAdapter = _MapAdapter(offline: true),
      );

      await pumpApp(tester, offlineRepo);
      router.go('/thread/42');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('离线主贴'), findsWidgets);
      expect(find.textContaining('离线楼层'), findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
      expect(find.byType(LoadingView), findsNothing);
    });

    testWidgets('「我的 → 清空缓存」可清空帖子、图片与列表缓存', (tester) async {
      final repo = _GatedRepo();
      await tester.runAsync(() async {
        await Utils.instance.writeMeta(
          AppRepository.threadDetailKey(42),
          _detailJson('待清空主贴', '<p>待清空楼层</p>'),
        );
        await Utils.instance.writeMeta('site_info', {'site_name': '测试社区'});
        final image = File('${tempCache.path}/images/0123456789abcdef0123456789abcdef.bbs');
        await image.writeAsBytes(Uint8List.fromList([1, 2, 3]));
      });
      final before = await tester.runAsync(() => Utils.instance.cacheStats());
      expect(before!.metaCount, greaterThan(0));
      expect(before.imageCount, 1);

      await pumpApp(tester, repo);
      router.go('/me');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.ensureVisible(find.text('清空缓存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('清空缓存'));
      await tester.pump();
      expect(find.text('确认'), findsNothing);
      expect(find.text('清空本地缓存'), findsOneWidget);
      await tester.tap(find.text('清空'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final after = await tester.runAsync(() => Utils.instance.cacheStats());
      expect(after!.count, 0);
      expect(AppRepository.cachedThreadDetail(42), isNull);
      expect(AppRepository.cachedSite(), isNull);
      expect(find.text('本地缓存已清空'), findsOneWidget);
    });
  });
}
