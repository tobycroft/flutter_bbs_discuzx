import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/core/predownload_engine.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/models.dart';
import 'package:bbs_discuzx/data/repositories.dart';
import 'package:bbs_discuzx/state/predownload_controller.dart';

class _FakeRepo extends AppRepository {
  _FakeRepo() : super(ApiClient());

  List<ThreadRow> rows = [
    ThreadRow.fromJson({'tid': 1, 'dateline': 100, 'lastpost': 100, 'replies': 0}),
    ThreadRow.fromJson({'tid': 2, 'dateline': 99, 'lastpost': 99, 'replies': 0}),
    ThreadRow.fromJson({'tid': 3, 'dateline': 98, 'lastpost': 98, 'replies': 0}),
  ];
  List<BannerItem> banners = const [];
  String imageUrl = '';
  void Function()? onDetail;
  final Set<int> detailCalls = <int>{};
  final Set<int> forumDetailCalls = <int>{};
  final Set<int> forumThreadsCalls = <int>{};
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) async {
    final page = ThreadPage(
      list: beforeTid > 0
          ? rows.where((r) => r.tid < beforeTid).toList()
          : rows,
      hasMore: false,
    );
    await Utils.instance.writeMeta(
      AppRepository.latestThreadsKey(
        beforeDateline: beforeDateline,
        beforeTid: beforeTid,
        limit: limit,
      ),
      {
        'list': [
          for (final r in page.list)
            {
              'tid': r.tid,
              'dateline': r.dateline,
              'lastpost': r.lastpost,
              'replies': r.replies,
            },
        ],
        'has_more': false,
      },
    );
    return page;
  }

  @override
  Future<List<BannerItem>> dashboardImages() async => banners;

  @override
  Future<SiteInfo> site() async => const SiteInfo(siteName: '测试站', siteLogo: '');

  @override
  Future<List<ThreadRow>> dashboardThreads() async => rows;

  @override
  Future<List<ThreadRow>> dashboardReplies() async => rows;

  @override
  Future<List<ThreadRow>> dashboardHot() async => rows;

  @override
  Future<List<ForumGroup>> tree() async {
    final groups = [
      ForumGroup(
        id: 1,
        name: '分组',
        forums: [
          Forum(
            fid: 11,
            name: '板块 A',
            subforums: [
              Forum(fid: 12, name: '子版块 B', canAccess: true),
            ],
          ),
          Forum(fid: 13, name: '容器', isContainer: true),
        ],
      ),
    ];
    await Utils.instance.writeMeta('forum_tree', [
      for (final g in groups)
        {
          'group_id': g.id,
          'name': g.name,
          'forums': [
            for (final f in g.forums)
              {
                'fid': f.fid,
                'name': f.name,
                'is_container': f.isContainer ? 1 : 0,
                'subforums': [
                  for (final s in f.subforums) {'fid': s.fid, 'name': s.name},
                ],
              },
          ],
        },
    ]);
    return groups;
  }

  @override
  Future<Forum> forumDetail(int fid) async {
    forumDetailCalls.add(fid);
    final forum = Forum(fid: fid, name: '板块 $fid');
    await Utils.instance.writeMeta('forum_$fid', {
      'fid': fid,
      'name': forum.name,
    });
    return forum;
  }

  @override
  Future<ThreadPage> forumThreads(
    int fid, {
    String order = 'lastpost',
    String cursor = '',
    int beforeTid = 0,
    int typeid = 0,
    int digest = 0,
    int limit = 20,
  }) async {
    forumThreadsCalls.add(fid);
    final page = ThreadPage(list: rows, hasMore: false);
    await Utils.instance.writeMeta(
      AppRepository.forumThreadsKey(
        fid,
        order: order,
        cursor: cursor,
        beforeTid: beforeTid,
        typeid: typeid,
        digest: digest,
      ),
      {
        'list': [
          for (final r in page.list)
            {
              'tid': r.tid,
              'dateline': r.dateline,
              'lastpost': r.lastpost,
              'replies': r.replies,
            },
        ],
        'has_more': false,
      },
    );
    return page;
  }

  @override
  Future<ThreadDetail> threadDetail(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) async {
    detailCalls.add(tid);
    onDetail?.call();
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      final raw = {
        'thread': {
          'tid': tid,
          'title': '主题 $tid',
          'content_html': imageUrl.isEmpty
              ? '<p>正文 $tid</p>'
              : '<p>正文 $tid</p><img src="$imageUrl" />',
        },
        'posts': [
          {'pid': tid * 10, 'position': 1, 'content_html': '楼层 $tid'},
        ],
        'attachments': const [],
      };
      // 与真实仓库 _cachedGet 一致：成功即写入本地详情缓存。
      await Utils.instance.writeMeta(
        AppRepository.threadDetailKey(
          tid,
          page: page,
          limit: limit,
          authorOnly: authorOnly,
        ),
        raw,
      );
      return ThreadDetail.fromJson(raw);
    } finally {
      inFlight--;
    }
  }
}

void main() {
  late Directory tempCache;
  late List<String> warmed;
  late PreDownloadEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.currentUid = '';
    Utils.instance.clearMeta();
    tempCache = Directory.systemTemp.createTempSync('bbs_predownload_engine_test');
    await Utils.instance.init(rootOverride: tempCache);
    warmed = <String>[];
    engine = PreDownloadEngine(
      warmer: (url) async {
        warmed.add(url);
      },
      hasImage: (url) async => warmed.contains(url),
    );
  });

  tearDown(() {
    Utils.instance.clearMeta();
    try {
      tempCache.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('主开关关闭时不执行任何下载', () async {
    final repo = _FakeRepo();
    await engine.maybeRun(
      repo,
      const PreDownloadState(enabled: false),
    );
    expect(repo.detailCalls, isEmpty);
    expect(warmed, isEmpty);
  });

  test('开启且内容更新时多线程拉取首页帖子并预热图片，内容未更新不重复下载',
      () async {
    const imageUrl = 'https://cdn.test/pic.jpg';
    final repo = _FakeRepo()
      ..imageUrl = imageUrl
      ..banners = [BannerItem(tid: 1, url: imageUrl)];
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': true,
      'concurrency': 3,
    });

    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, {1, 2, 3});
    expect(repo.maxInFlight, greaterThan(1));
    expect(repo.maxInFlight, lessThanOrEqualTo(3));
    expect(warmed, contains(imageUrl));
    expect(
      Utils.instance.readMeta<String>(preDownloadSignatureKey(), (raw) => '$raw'),
      isNotNull,
    );

    // 内容未变化：再次打开应用不重复下载。
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls.length, 3);
    expect(warmed.length, 1);

    // 首页出现新主题：触发新一批下载，已缓存的三条不重复拉取。
    repo.rows = [
      ThreadRow.fromJson({'tid': 4, 'dateline': 101, 'lastpost': 101, 'replies': 0}),
      ...repo.rows,
    ];
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, contains(4));
    expect(repo.detailCalls.length, 4);
  });

  test('首页缓存被清理时，即使内容指纹不变也会补齐缺失详情', () async {
    final repo = _FakeRepo();
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': false,
      'concurrency': 2,
    });
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, {1, 2, 3});

    await Utils.instance.removeMeta(AppRepository.threadDetailKey(2));
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, {1, 2, 3});
  });

  test('首页刷新传入新列表时立即主动预下载新增帖子及其图片', () async {
    const imageUrl = 'https://cdn.test/new.jpg';
    final repo = _FakeRepo()..imageUrl = imageUrl;
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': true,
      'concurrency': 4,
    });
    final freshRows = [
      ThreadRow.fromJson({'tid': 4, 'dateline': 101, 'lastpost': 101, 'replies': 0}),
      ThreadRow.fromJson({'tid': 5, 'dateline': 102, 'lastpost': 102, 'replies': 0}),
    ];

    await engine.maybeRun(repo, state, homeRows: freshRows);
    expect(repo.detailCalls, containsAll([4, 5]));
    expect(warmed, contains(imageUrl));
    expect(
      AppRepository.cachedThreadDetail(4),
      isNotNull,
    );
  });

  test('runForThreads 针对指定 tid 按并发数主动缓存详情与图片', () async {
    const imageUrl = 'https://cdn.test/thread.jpg';
    final repo = _FakeRepo()..imageUrl = imageUrl;
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': true,
      'concurrency': 3,
    });

    await engine.runForThreads(repo, state, const [7, 8, 9]);
    expect(repo.detailCalls, {7, 8, 9});
    expect(repo.maxInFlight, greaterThan(1));
    expect(repo.maxInFlight, lessThanOrEqualTo(3));
    expect(warmed, contains(imageUrl));
  });

  test('完成指纹按登录态隔离，游客与登录账号互不误判', () async {
    final repo = _FakeRepo();
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': false,
      'concurrency': 1,
    });

    ApiClient.currentUid = '';
    await engine.maybeRun(repo, state);
    final guestKey = preDownloadSignatureKey();
    expect(Utils.instance.readMeta<String>(guestKey, (raw) => '$raw'), isNotNull);

    ApiClient.currentUid = '42';
    final userKey = preDownloadSignatureKey();
    expect(userKey, isNot(guestKey));
    expect(Utils.instance.readMeta<String>(userKey, (raw) => '$raw'), isNull);
    repo.detailCalls.clear();
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, {1, 2, 3});
    expect(Utils.instance.readMeta<String>(userKey, (raw) => '$raw'), isNotNull);
  });

  test('线程数设为 1 时严格串行下载', () async {
    final repo = _FakeRepo()
      ..rows = List.generate(
        6,
        (i) => ThreadRow.fromJson({
          'tid': i + 1,
          'dateline': 100 - i,
          'lastpost': 100 - i,
          'replies': 0,
        }),
      );
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': false,
      'concurrency': 1,
    });
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls.length, 6);
    expect(repo.maxInFlight, 1);
  });

  test('仅帖子预下载时不预热图片', () async {
    const imageUrl = 'https://cdn.test/pic.jpg';
    final repo = _FakeRepo()
      ..imageUrl = imageUrl
      ..banners = [BannerItem(tid: 1, url: imageUrl)];
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': false,
      'concurrency': 2,
    });
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls.length, 3);
    expect(warmed, isEmpty);
  });

  test('主开关在运行中被关闭时不写入已完成指纹', () async {
    final repo = _FakeRepo();
    final state = PreDownloadState.fromRaw({
      'enabled': true,
      'thread_enabled': true,
      'image_enabled': false,
      'concurrency': 1,
    });
    await engine.maybeRun(repo, state, isStillEnabled: () => true);
    expect(
      Utils.instance.readMeta<String>(preDownloadSignatureKey(), (raw) => '$raw'),
      isNotNull,
    );

    await Utils.instance.removeMeta(preDownloadSignatureKey());
    repo.detailCalls.clear();
    repo.rows = [
      ThreadRow.fromJson({'tid': 9, 'dateline': 200, 'lastpost': 200, 'replies': 0}),
      ...repo.rows,
    ];
    var enabled = true;
    repo.onDetail = () => enabled = false;
    await engine.maybeRun(repo, state, isStillEnabled: () => enabled);
    expect(repo.detailCalls, {9});
    expect(
      Utils.instance.readMeta<String>(preDownloadSignatureKey(), (raw) => '$raw'),
      isNull,
    );
  });

  test('启动主动预热会在打开版块页之前缓存首页与各可访问版块详情和列表', () async {
    final repo = _FakeRepo();
    await AppRepository.prefetchHomeAndForums(repo);
    expect(repo.forumDetailCalls, {11, 12});
    expect(repo.forumThreadsCalls, {11, 12});
    expect(AppRepository.cachedLatestThreads()?.list.length, 3);
    expect(AppRepository.cachedForumThreads(11)?.list.length, 3);
    expect(AppRepository.cachedForumThreads(12)?.list.length, 3);
  });
}
