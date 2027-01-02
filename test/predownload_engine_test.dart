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
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) async =>
      ThreadPage(list: rows, hasMore: false);

  @override
  Future<List<BannerItem>> dashboardImages() async => banners;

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
      return ThreadDetail.fromJson({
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
      });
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
    engine = PreDownloadEngine(warmer: (url) async {
      warmed.add(url);
    });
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
      Utils.instance.readMeta<String>('predownload_signature', (raw) => '$raw'),
      isNotNull,
    );

    // 内容未变化：再次打开应用不重复下载。
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls.length, 3);
    expect(warmed.length, 1);

    // 首页出现新主题：触发新一批下载。
    repo.rows = [
      ThreadRow.fromJson({'tid': 4, 'dateline': 101, 'lastpost': 101, 'replies': 0}),
      ...repo.rows,
    ];
    await engine.maybeRun(repo, state);
    expect(repo.detailCalls, contains(4));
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
      Utils.instance.readMeta<String>('predownload_signature', (raw) => '$raw'),
      isNotNull,
    );

    Utils.instance.removeMeta('predownload_signature');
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
      Utils.instance.readMeta<String>('predownload_signature', (raw) => '$raw'),
      isNull,
    );
  });
}
