import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/repositories.dart';
import '../state/predownload_controller.dart';
import 'utils.dart';

/// 首页预下载最多向后翻页数（每页 20 条，上限 200 条，避免无限分页占满流量与存储）。
const int preDownloadMaxHomePages = 10;

/// 按登录态隔离的完成指纹键：游客与不同账号各自独立，避免切号后误判「已下载」。
@visibleForTesting
String preDownloadSignatureKey() =>
    'predownload_signature_${AppRepository.scopePrefix()}';

/// 首页内容指纹：任一主题的发帖时间、最后回复时间或回复数变化都视为「内容更新」。
@visibleForTesting
String homeSignature(List<ThreadRow> rows) => rows
    .map((t) => '${t.tid}:${t.dateline}:${t.lastpost}:${t.replies}')
    .join('|');

/// 提取帖子主贴、各楼层正文及附件里的图片地址（按缓存唯一 ID 去重）。
@visibleForTesting
List<String> extractImageUrls(ThreadDetail detail) {
  final regex = RegExp(
    r'''<img\b[^>]*\bsrc\s*=\s*["']?([^"'\s>]+)''',
    caseSensitive: false,
  );
  final urls = <String>[];
  final seen = <String>{};

  void collect(String html) {
    for (final match in regex.allMatches(html)) {
      final url = match.group(1)?.trim() ?? '';
      if (!url.startsWith('http')) continue;
      if (seen.add(Utils.cacheKey(url))) urls.add(url);
    }
  }

  collect(detail.info.contentHtml);
  for (final post in detail.posts) {
    collect(post.contentHtml);
  }
  for (final attachment in detail.attachments) {
    final url = attachment.url.trim();
    if (url.startsWith('http') && seen.add(Utils.cacheKey(url))) {
      urls.add(url);
    }
  }
  return urls;
}

/// 后台主动预下载引擎。
///
/// 负责在打开应用、首页内容更新、回到前台或下拉刷新时，抢在用户点开帖子之前
/// 把帖子详情与帖内图片写入既有本地缓存；用 [concurrency] 个工作协程并发消费队列。
/// 已缓存的帖子不重复下载，缓存缺失或上次失败会在下次触发时补齐；只有全部成功
/// 且主开关仍开启才写入当前账号域的完成指纹。
class PreDownloadEngine {
  PreDownloadEngine({
    Future<void> Function(String url)? warmer,
    Future<bool> Function(String url)? hasImage,
  })  : _warmImage = warmer ?? Utils.instance.warm,
        _hasImage = hasImage ?? Utils.instance.hasLocal;

  static final PreDownloadEngine instance = PreDownloadEngine();

  final Future<void> Function(String url) _warmImage;
  final Future<bool> Function(String url) _hasImage;
  bool _running = false;
  final Set<int> _pendingTids = <int>{};

  Set<int> _drainPending() {
    if (_pendingTids.isEmpty) return const <int>{};
    final drained = Set<int>.from(_pendingTids);
    _pendingTids.clear();
    return drained;
  }

  /// 启动 / 首页列表更新时调用；[homeRows] 可直接复用首页刚拉取的结果，省一次请求。
  Future<void> maybeRun(
    AppRepository repo,
    PreDownloadState settings, {
    bool Function()? isStillEnabled,
    List<ThreadRow>? homeRows,
  }) async {
    if (!settings.enabled || !settings.threadEnabled) return;
    final stillEnabled = isStillEnabled ?? (() => true);
    if (!stillEnabled()) return;
    if (_running) {
      if (homeRows != null) {
        for (final row in homeRows) {
          if (row.tid > 0) _pendingTids.add(row.tid);
        }
      }
      return;
    }
    _running = true;
    try {
      final firstPage = homeRows != null
          ? ThreadPage(list: homeRows, hasMore: true)
          : await repo.latestThreads(limit: 20);
      if (firstPage.list.isEmpty || !stillEnabled()) return;

      final signature = [
        AppRepository.scopePrefix(),
        '${settings.threadEnabled ? 1 : 0}${settings.imageEnabled ? 1 : 0}',
        homeSignature(firstPage.list),
      ].join('|');
      final lastSignature = Utils.instance.readMeta<String>(
        preDownloadSignatureKey(),
        (raw) => '$raw',
      );
      final changed = signature != lastSignature;

      final tids = <int>{..._drainPending()};
      var page = firstPage;
      // 内容有更新时按游标翻取首页新贴；内容未变时只补齐首页缓存缺失项。
      final pagesToScan = changed ? preDownloadMaxHomePages : 1;
      for (var i = 0; i < pagesToScan; i++) {
        for (final row in page.list) {
          if (row.tid > 0) tids.add(row.tid);
        }
        if (!changed || !page.hasMore || page.list.isEmpty || !stillEnabled()) {
          break;
        }
        final last = page.list.last;
        try {
          page = await repo.latestThreads(
            beforeDateline: last.dateline == null ? '' : '${last.dateline}',
            beforeTid: last.tid,
          );
        } catch (_) {
          break; // 翻页失败时保留已获取部分，不阻断已有帖子下载。
        }
      }
      if (!stillEnabled() || tids.isEmpty) return;

      final missing = tids
          .where((tid) => AppRepository.cachedThreadDetail(tid) == null)
          .toList();
      final completed = await _process(
        repo,
        settings,
        missing,
        stillEnabled,
        includeBanners: true,
      );
      final pending = _drainPending();
      for (final tid in pending) {
        if (tid > 0) _pendingTids.add(tid);
      }
      if (changed &&
          completed &&
          pending.isEmpty &&
          tids.every((tid) => AppRepository.cachedThreadDetail(tid) != null) &&
          stillEnabled()) {
        await Utils.instance.writeMeta(preDownloadSignatureKey(), signature);
      }
    } finally {
      _running = false;
    }
  }

  /// 针对已知的一批 tid 立即主动预下载（例如首页刷新后新增的两个新帖）。
  Future<void> runForThreads(
    AppRepository repo,
    PreDownloadState settings,
    Iterable<int> tids, {
    bool Function()? isStillEnabled,
  }) async {
    if (!settings.enabled || !settings.threadEnabled) return;
    final stillEnabled = isStillEnabled ?? (() => true);
    if (!stillEnabled()) return;
    if (_running) {
      for (final tid in tids) {
        if (tid > 0) _pendingTids.add(tid);
      }
      return;
    }
    _running = true;
    try {
      final targets = <int>{...tids.where((t) => t > 0), ..._drainPending()}
          .where((tid) => AppRepository.cachedThreadDetail(tid) == null)
          .toList();
      if (!stillEnabled() || targets.isEmpty) return;
      await _process(
        repo,
        settings,
        targets,
        stillEnabled,
        includeBanners: false,
      );
    } finally {
      _running = false;
    }
  }

  /// 分两阶段并发消费：先按 [concurrency] 拉取帖子详情并收集帖内图片，
  /// 再按相同并发数预热尚未缓存的图片；返回是否全部任务均无异常完成。
  Future<bool> _process(
    AppRepository repo,
    PreDownloadState settings,
    List<int> tids,
    bool Function() stillEnabled, {
    required bool includeBanners,
  }) async {
    final concurrency = settings.concurrency.clamp(
      minPreDownloadThreads,
      maxPreDownloadThreads,
    );
    var allSucceeded = true;
    final images = <String>[];
    final seenImages = <String>{};

    void enqueueImages(Iterable<String> urls) {
      for (final url in urls) {
        if (seenImages.add(Utils.cacheKey(url))) images.add(url);
      }
    }

    if (settings.imageEnabled && includeBanners) {
      try {
        final banners = await repo.dashboardImages();
        enqueueImages(banners
            .map((b) => b.url.trim())
            .where((url) => url.startsWith('http')));
      } catch (_) {}
    }

    final threadQueue = Queue<int>();
    for (final tid in tids) {
      threadQueue.add(tid);
    }

    void drainPending() {
      for (final tid in _drainPending()) {
        if (tid > 0 && AppRepository.cachedThreadDetail(tid) == null) {
          threadQueue.add(tid);
        }
      }
    }

    Future<void> threadWorker() async {
      while (stillEnabled()) {
        drainPending();
        if (threadQueue.isEmpty) return;
        final tid = threadQueue.removeFirst();
        try {
          final detail = await repo.threadDetail(tid);
          if (settings.imageEnabled) enqueueImages(extractImageUrls(detail));
        } catch (_) {
          // 单条失败不影响其余任务，下次启动或刷新时补齐。
          allSucceeded = false;
        }
      }
    }

    await Future.wait<void>(
      List.generate(concurrency, (_) => threadWorker()),
    );
    drainPending();

    if (settings.imageEnabled && images.isNotEmpty && stillEnabled()) {
      final imageQueue = Queue<String>()..addAll(images);
      Future<void> imageWorker() async {
        while (stillEnabled() && imageQueue.isNotEmpty) {
          final url = imageQueue.removeFirst();
          try {
            if (!await _hasImage(url)) await _warmImage(url);
          } catch (_) {
            allSucceeded = false;
          }
        }
      }

      await Future.wait<void>(
        List.generate(concurrency, (_) => imageWorker()),
      );
    }
    return allSucceeded && stillEnabled();
  }
}
