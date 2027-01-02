import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/repositories.dart';
import '../state/predownload_controller.dart';
import 'utils.dart';

/// 首页预下载最多向后翻页数（每页 20 条，上限 200 条，避免无限分页占满流量与存储）。
const int preDownloadMaxHomePages = 10;
const String _signatureMetaKey = 'predownload_signature';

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

class _Task {
  const _Task.thread(this.tid) : url = '';
  const _Task.image(this.url) : tid = 0;

  final int tid;
  final String url;
  bool get isThread => tid > 0;
}

/// 后台预下载引擎：仅在开启主开关且首页内容有更新时运行。
///
/// 用 [concurrency] 个并发工作协程（线程）消费任务队列：先拉取首页新贴详情，
/// 再把帖内图片加入同一队列并发预热到既有本地缓存；单项失败静默忽略，
/// 全部完成后才记录指纹，下次打开若内容未更新则不再重复下载。
class PreDownloadEngine {
  PreDownloadEngine({Future<void> Function(String url)? warmer})
      : _warmImage = warmer ?? Utils.instance.warm;

  static final PreDownloadEngine instance = PreDownloadEngine();

  final Future<void> Function(String url) _warmImage;
  bool _running = false;

  Future<void> maybeRun(
    AppRepository repo,
    PreDownloadState settings, {
    bool Function()? isStillEnabled,
  }) async {
    if (!settings.enabled || !settings.threadEnabled || _running) return;
    final stillEnabled = isStillEnabled ?? (() => true);
    if (!stillEnabled()) return;
    _running = true;
    try {
      // 第一页与页面自身刷新共享请求，不重复走网络。
      final firstPage = await repo.latestThreads(limit: 20);
      if (firstPage.list.isEmpty || !stillEnabled()) return;
      final signature = [
        AppRepository.scopePrefix(),
        '${settings.threadEnabled ? 1 : 0}${settings.imageEnabled ? 1 : 0}',
        homeSignature(firstPage.list),
      ].join('|');
      final lastSignature = Utils.instance.readMeta<String>(
        _signatureMetaKey,
        (raw) => '$raw',
      );
      if (signature == lastSignature) return;

      // 游标翻完首页新贴列表，收集所有待预下载的帖子 tid。
      final tids = <int>{};
      var page = firstPage;
      for (var i = 0; i < preDownloadMaxHomePages; i++) {
        for (final row in page.list) {
          if (row.tid > 0) tids.add(row.tid);
        }
        if (!page.hasMore || page.list.isEmpty || !stillEnabled()) break;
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

      final queue = Queue<_Task>();
      for (final tid in tids) {
        queue.add(_Task.thread(tid));
      }
      final seenImages = <String>{};
      if (settings.imageEnabled) {
        try {
          final banners = await repo.dashboardImages();
          for (final banner in banners) {
            final url = banner.url.trim();
            if (url.startsWith('http') &&
                seenImages.add(Utils.cacheKey(url))) {
              queue.add(_Task.image(url));
            }
          }
        } catch (_) {}
      }

      final concurrency = settings.concurrency.clamp(
        minPreDownloadThreads,
        maxPreDownloadThreads,
      );
      var busy = 0;
      Future<void> worker() async {
        while (stillEnabled()) {
          if (queue.isEmpty) {
            // 还有 worker 正在拉取帖子详情，稍候以接收其追加的帖内图片任务。
            if (busy == 0) break;
            await Future<void>.delayed(const Duration(milliseconds: 5));
            continue;
          }
          final task = queue.removeFirst();
          busy++;
          try {
            if (task.isThread) {
              final detail = await repo.threadDetail(task.tid);
                if (settings.imageEnabled) {
                  for (final url in extractImageUrls(detail)) {
                    if (seenImages.add(Utils.cacheKey(url))) {
                      queue.add(_Task.image(url));
                    }
                  }
                }
            } else {
              await _warmImage(task.url);
            }
          } catch (_) {
            // 单条失败不影响其余任务，下次内容更新会重新尝试。
          } finally {
            busy--;
          }
        }
      }

      await Future.wait<void>(
        List.generate(concurrency, (_) => worker()),
      );
      if (queue.isEmpty && stillEnabled()) {
        await Utils.instance.writeMeta(_signatureMetaKey, signature);
      }
    } finally {
      _running = false;
    }
  }
}
