import 'package:crypto/crypto.dart';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/utils.dart';
import 'models.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
final repositoryProvider = Provider<AppRepository>(
  (ref) => AppRepository(ref.watch(apiClientProvider)),
);

/// 与 vue_bbs_DiscuzX/src/api/index.js 一一对应的 /v1 接口封装。
class AppRepository {
  AppRepository(this._api);

  final ApiClient _api;
  final Map<String, Future<dynamic>> _inflight = {};

  Future<dynamic> get(String path, {Map<String, dynamic>? queryParameters}) =>
      _api.get(path, queryParameters: queryParameters);

  /// 同一 GET 的并发调用共享同一个请求，避免启动预取与页面首刷重复下载。
  Future<dynamic> _getOnce(String path, {Map<String, dynamic>? queryParameters}) {
    // 带上登录态前缀，避免登录切换瞬间的并发请求把游客响应写入账号缓存。
    final key = '${scopePrefix()}|$path?${queryParameters ?? const <String, dynamic>{}}';
    final running = _inflight[key];
    if (running != null) return running;
    final future = _api.get(path, queryParameters: queryParameters);
    // 注意：必须用语句块，避免把 remove 返回的 Future 当成 whenComplete 的待等待结果。
    final tracked = future.whenComplete(() {
      _inflight.remove(key);
    });
    _inflight[key] = tracked;
    return tracked;
  }

  // ---------------- 本地缓存键与通用读取 ----------------

  /// 登录态隔离前缀：不同账号（含游客）的私有数据互不串用。
  static String? userScopePrefix() => ApiClient.currentUid.isEmpty
      ? null
      : 'u${ApiClient.currentUid}_';

  static String scopePrefix() => userScopePrefix() ?? 'g_';

  static String _hash(String raw) => md5.convert(utf8.encode(raw)).toString();

  static String threadDetailKey(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) =>
      '${scopePrefix()}td_${tid}_${page}_${limit}_${authorOnly ? 1 : 0}';

  static String threadPermissionKey(int tid) => '${scopePrefix()}tp_$tid';

  static String likeStatusKey(int tid) => '${scopePrefix()}ls_$tid';

  static String userCardsKey(List<int> uids) {
    final ids = uids.where((u) => u > 0).toSet().join(',');
    return '${scopePrefix()}uc_${_hash(ids)}';
  }

  static String userInfoKey(int uid) => '${scopePrefix()}ui_$uid';

  static String userThreadsKey(int uid, {int beforeTid = 0, int limit = 20}) =>
      '${scopePrefix()}ut_${uid}_${beforeTid}_$limit';

  static String myListKey(String kind) => '${scopePrefix()}my_$kind';

  static String notificationsKey() => '${scopePrefix()}nt';

  static String latestThreadsKey({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) =>
      beforeDateline.isEmpty && beforeTid == 0
          ? 'latest_threads_$limit'
          : 'latest_more_${limit}_${_hash('$beforeDateline|$beforeTid')}';

  static String forumThreadsKey(
    int fid, {
    String order = 'lastpost',
    String cursor = '',
    int beforeTid = 0,
    int typeid = 0,
    int digest = 0,
  }) =>
      cursor.isEmpty && beforeTid == 0
          ? 'forum_threads_${fid}_${order}_${typeid}_$digest'
          : 'forum_more_${fid}_${order}_${typeid}_${digest}_${_hash('$cursor|$beforeTid')}';

  /// 同步读取任意缓存值，供页面首帧直接展示。
  static T? cached<T>(String key, T Function(dynamic raw) decoder) =>
      Utils.instance.readMeta(key, decoder);

  /// 退出登录时清理该账号的私有缓存，避免下一位登录者看到前一位的离线数据。
  static Future<void> clearCurrentUserCache() async {
    final prefix = userScopePrefix();
    if (prefix == null) return;
    await Utils.instance.removeMetaWhere((k) => k.startsWith(prefix));
  }

  /// 通用「联网写缓存 + 失败回退缓存」GET：
  /// 正常时把接口原始响应落盘；断网/接口失败时若已有本地缓存则直接返回，保证离线可用。
  Future<dynamic> _cachedGet(
    String key,
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final raw = await _getOnce(path, queryParameters: queryParameters);
      await Utils.instance.writeMeta(key, raw);
      return raw;
    } catch (e) {
      final cachedRaw = Utils.instance.readMeta<dynamic>(key, (v) => v);
      if (cachedRaw != null) return cachedRaw;
      rethrow;
    }
  }

  // ---------------- 认证 ----------------

  Future<CaptchaData> captcha() async =>
      CaptchaData.fromJson(await _api.get('/auth/captcha'));

  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
    required String turnstileToken,
  }) async {
    final data = await _api.post('/auth/login', data: {
      'username': username,
      'password': password,
      'turnstile_token': turnstileToken,
      'client': ApiConfig.loginChannel,
    });
    return asMap(data);
  }

  Future<Map<String, dynamic>> register({
    required String username,
    required String password,
    required String turnstileToken,
  }) async {
    final data = await _api.post('/auth/register', data: {
      'username': username,
      'password': password,
      'turnstile_token': turnstileToken,
      'client': ApiConfig.loginChannel,
    });
    return asMap(data);
  }

  Future<void> logout() async {
    await _api.post('/auth/logout');
  }

  // ---------------- 论坛 ----------------

  /// 首帧同步读取缓存的社区名，避免每次进入都要等网络返回才显示。
  static SiteInfo? cachedSite() =>
      Utils.instance.readMeta('site_info', (raw) => SiteInfo.fromJson(raw));

  static List<ForumGroup> cachedTree() =>
      Utils.instance.readMeta('forum_tree', forumGroupsFromJson) ?? const [];

  static List<BannerItem> cachedDashboardImages() =>
      Utils.instance.readMeta('banners',
          (raw) => asList(raw).map(BannerItem.fromJson).toList()) ??
      const [];

  static Forum? cachedForum(int fid) =>
      Utils.instance.readMeta('forum_$fid', (raw) => Forum.fromJson(raw)) ??
      findForumInGroups(cachedTree(), fid);

  /// 首页「新贴」首屏缓存（同步读取，供首帧直接展示）。
  static ThreadPage? cachedLatestThreads({int limit = 20}) =>
      Utils.instance.readMeta('latest_threads_$limit', ThreadPage.fromJson);

  /// 版块目录「最新 / 回复 / 热门」标签缓存。
  static List<ThreadRow> cachedDashboardThreads() =>
      Utils.instance.readMeta('dashboard_threads', _threadRows) ?? const [];

  static List<ThreadRow> cachedDashboardReplies() =>
      Utils.instance.readMeta('dashboard_replies', _threadRows) ?? const [];

  static List<ThreadRow> cachedDashboardHot() =>
      Utils.instance.readMeta('dashboard_hot', _threadRows) ?? const [];

  /// 版块详情页首屏主题列表缓存（含排序、筛选与游标页）。
  static ThreadPage? cachedForumThreads(
    int fid, {
    String order = 'lastpost',
    String cursor = '',
    int beforeTid = 0,
    int typeid = 0,
    int digest = 0,
  }) =>
      Utils.instance.readMeta(
        forumThreadsKey(
          fid,
          order: order,
          cursor: cursor,
          beforeTid: beforeTid,
          typeid: typeid,
          digest: digest,
        ),
        ThreadPage.fromJson,
      );

  static List<ThreadRow> _threadRows(dynamic raw) =>
      asList(raw).map(ThreadRow.fromJson).toList();

  /// 主动预热的版块数量上限（含子版块），避免版块过多时一次性占满流量。
  static const int prefetchMaxForums = 60;

  /// 进入 APP 后并发刷新首页与版块目录的全部首屏数据，结果写入本地缓存，
  /// 并在用户点进任何版块之前主动预热可访问版块的详情与首屏主题列表。
  /// 单项失败不影响其余请求；与页面自身的刷新共享并发请求。
  static Future<void> prefetchHomeAndForums(AppRepository repo) {
    final treeFuture = _ignore(repo.tree());
    return Future.wait<void>([
      _ignore(repo.site()),
      _ignore(repo.dashboardImages()),
      _ignore(repo.latestThreads(limit: 20)),
      treeFuture,
      _ignore(repo.dashboardThreads()),
      _ignore(repo.dashboardReplies()),
      _ignore(repo.dashboardHot()),
      treeFuture.then((_) => _prefetchForums(repo)),
    ]);
  }

  static Future<void> _prefetchForums(AppRepository repo) async {
    final fids = <int>{};
    void collect(Forum forum) {
      if (forum.fid > 0 && !forum.isContainer) fids.add(forum.fid);
      for (final sub in forum.subforums) {
        if (sub.canAccess) collect(sub);
      }
    }

    for (final group in visibleForumGroups(cachedTree())) {
      for (final forum in group.forums) {
        collect(forum);
      }
    }
    final targets = fids.take(prefetchMaxForums).toList();
    // 分批并发，既尽快完成预热，又避免对服务器瞬时打出上百个请求。
    const batchSize = 6;
    for (var i = 0; i < targets.length; i += batchSize) {
      final batch = targets.skip(i).take(batchSize);
      await Future.wait<void>([
        for (final fid in batch) ...[
          _ignore(repo.forumDetail(fid)),
          _ignore(repo.forumThreads(fid)),
        ],
      ]);
    }
  }

  static Future<void> _ignore(Future<dynamic> future) async {
    try {
      await future;
    } catch (_) {
      // 单个接口失败时保留已有缓存，页面仍可正常展示。
    }
  }

  Future<SiteInfo> site() async =>
      SiteInfo.fromJson(await _cachedGet('site_info', '/forum/site'));

  Future<ForumStats> stats() async => ForumStats.fromJson(await _api.get('/forum/stats'));

  Future<List<ForumGroup>> tree() async =>
      forumGroupsFromJson(asList(await _cachedGet('forum_tree', '/forum/tree')));

  Future<List<ThreadRow>> dashboardThreads() async => asList(
          await _cachedGet('dashboard_threads', '/forum/dashboard/threads'))
      .map(ThreadRow.fromJson)
      .toList();

  Future<List<ThreadRow>> dashboardReplies() async => asList(
          await _cachedGet('dashboard_replies', '/forum/dashboard/replies'))
      .map(ThreadRow.fromJson)
      .toList();

  Future<List<ThreadRow>> dashboardHot() async =>
      asList(await _cachedGet('dashboard_hot', '/forum/dashboard/hot'))
          .map(ThreadRow.fromJson)
          .toList();

  Future<List<BannerItem>> dashboardImages() async =>
      asList(await _cachedGet('banners', '/forum/dashboard/images'))
          .map(BannerItem.fromJson)
          .toList();

  /// 全站新贴游标分页，供首页无限滚动加载。
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) async {
    final raw = asMap(await _cachedGet(
      latestThreadsKey(
        beforeDateline: beforeDateline,
        beforeTid: beforeTid,
        limit: limit,
      ),
      '/forum/latest-threads',
      queryParameters: {
        if (beforeDateline.isNotEmpty) 'before_dateline': beforeDateline,
        if (beforeTid > 0) 'before_tid': beforeTid,
        'limit': limit,
      },
    ));
    return ThreadPage.fromJson(raw);
  }

  Future<Map<int, Map<String, dynamic>>> latestPosts() async {
    final raw = asMap(await _api.get('/forum/latest-posts'));
    return raw.map((key, value) => MapEntry(asInt(key), asMap(value)));
  }

  Future<Forum> forumDetail(int fid) async =>
      Forum.fromJson(await _cachedGet('forum_$fid', '/forum/$fid'));

  Future<ThreadPage> forumThreads(
    int fid, {
    String order = 'lastpost',
    String cursor = '',
    int beforeTid = 0,
    int typeid = 0,
    int digest = 0,
    int limit = 20,
  }) async {
    final query = <String, dynamic>{
      'order': order,
      'before_tid': beforeTid,
      'typeid': typeid,
      'digest': digest,
      'limit': limit,
    };
    if (cursor.isNotEmpty) {
      final orderKey = switch (order) {
        'views' || 'replies' || 'dateline' => 'before_$order',
        _ => 'before_lastpost',
      };
      query[orderKey] = cursor;
    }
    final raw = asMap(await _cachedGet(
      forumThreadsKey(
        fid,
        order: order,
        cursor: cursor,
        beforeTid: beforeTid,
        typeid: typeid,
        digest: digest,
      ),
      '/forum/$fid/threads',
      queryParameters: query,
    ));
    return ThreadPage.fromJson(raw);
  }

  Future<void> markForumRead(int fid) async {
    await _api.post('/forum/$fid/read');
    await _invalidateForumLists();
  }

  Future<void> markAllRead() async {
    await _api.post('/forum/read-all');
    await _invalidateForumLists();
  }

  Future<void> _invalidateForumLists() => Utils.instance.removeMetaWhere(
        (k) => k == 'forum_tree' ||
            k.startsWith('dashboard_') ||
            k.startsWith('forum_') && !k.startsWith('forum_threads_') && !k.startsWith('forum_more_'),
      );

  // ---------------- 主题 ----------------

  /// 主题详情缓存（含主贴 info、各楼层 posts 与 attachments）；首帧同步读取。
  static ThreadDetail? cachedThreadDetail(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) =>
      cached(
        threadDetailKey(tid, page: page, limit: limit, authorOnly: authorOnly),
        ThreadDetail.fromJson,
      );

  static Map<String, dynamic> cachedThreadPermission(int tid) =>
      cached(threadPermissionKey(tid), asMap) ?? const {};

  static bool cachedLikeStatus(int tid) =>
      cached(likeStatusKey(tid), (raw) => asBool(asMap(raw)['liked'])) ?? false;

  static Map<int, UserCard> cachedUserCards(List<int> uids) =>
      cached(userCardsKey(uids), _decodeUserCards) ?? const {};

  static Map<int, UserCard> _decodeUserCards(dynamic raw) => asMap(raw).map(
        (key, value) => MapEntry(asInt(key), UserCard.fromJson(value)),
      );

  /// 清理某个主题的全部页缓存（回复/编辑/删除后失效）。
  static Future<void> invalidateThreadDetail(int tid) =>
      Utils.instance.removeMetaWhere(
        (k) => k.startsWith('${scopePrefix()}td_${tid}_'),
      );

  Future<ThreadDetail> threadDetail(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) async {
    final path = authorOnly ? '/thread/$tid/author-posts' : '/thread/$tid';
    return ThreadDetail.fromJson(await _cachedGet(
      threadDetailKey(tid, page: page, limit: limit, authorOnly: authorOnly),
      path,
      queryParameters: {'page': page, 'limit': limit},
    ));
  }

  Future<Map<String, dynamic>> threadPermission(int tid) async =>
      asMap(await _cachedGet(threadPermissionKey(tid), '/thread/$tid/permission'));

  /// 点赞状态缓存（仅登录态使用；离线时沿用上次结果）。
  Future<bool> likeStatus(int tid) async => asBool(asMap(await _cachedGet(
        likeStatusKey(tid),
        '/interact/like/status',
        queryParameters: {'like_type': 1, 'item_id': tid},
      ))['liked']);

  Future<Map<String, dynamic>> createThread({
    required int fid,
    required String title,
    required String content,
    int typeid = 0,
    String? contentHtml,
  }) async {
    final data = asMap(await _api.post('/thread', data: {
      'fid': fid,
      'title': title,
      'typeid': typeid,
      'content': content,
      'content_html': ?contentHtml,
    }));
    await Utils.instance.removeMetaWhere((k) =>
        k.startsWith('latest_threads_') ||
        k.startsWith('latest_more_') ||
        k.startsWith('dashboard_') ||
        k.startsWith('forum_threads_${fid}_') ||
        k.startsWith('forum_more_${fid}_') ||
        k == myListKey('threads'));
    return data;
  }

  Future<void> replyThread(int tid, String content) async {
    await _api.post('/thread/$tid/reply', data: {'content': content});
    await invalidateThreadDetail(tid);
  }

  Future<void> updateThread(int tid, {String? title, String? content}) async {
    await _api.put('/thread/$tid', data: {
      'title': ?title,
      'content': ?content,
    });
    await invalidateThreadDetail(tid);
  }

  Future<void> deleteThread(int tid) async {
    await _api.delete('/thread/$tid');
    await invalidateThreadDetail(tid);
  }

  Future<void> setDisplayOrder(int tid, int level) async {
    await _api.put('/thread/$tid/displayorder', data: {'level': level});
    await invalidateThreadDetail(tid);
  }

  Future<void> setDigest(int tid, int level) async {
    await _api.put('/thread/$tid/digest', data: {'level': level});
    await invalidateThreadDetail(tid);
  }

  Future<void> setThreadIcon(int tid, String icon) async {
    await _api.put('/thread/$tid/icon', data: {'icon': icon});
    await invalidateThreadDetail(tid);
  }

  Future<void> moveThread(int tid, int fid) async {
    await _api.put('/thread/$tid/move', data: {'fid': fid});
    await invalidateThreadDetail(tid);
  }

  // ---------------- 用户与互动 ----------------

  /// 个人资料涉及权限与登录态，始终实时读取，不落离线缓存。
  Future<UserProfile> profile() async =>
      UserProfile.fromJson(await _api.get('/user/profile'));

  static Map<String, dynamic>? cachedUserInfo(int uid) =>
      cached<Map<String, dynamic>?>(
        userInfoKey(uid),
        (raw) => raw is Map ? Map<String, dynamic>.from(raw) : null,
      );

  static List<ThreadRow> cachedUserThreads(
    int uid, {
    int beforeTid = 0,
    int limit = 20,
  }) =>
      cached(
        userThreadsKey(uid, beforeTid: beforeTid, limit: limit),
        _decodeThreadRows,
      ) ??
      const [];

  static List<ThreadRow> cachedMyThreads() =>
      cached(myListKey('threads'), _decodeThreadRows) ?? const [];

  static List<ThreadRow> cachedMyReplies() =>
      cached(myListKey('replies'), _decodeThreadRows) ?? const [];

  static List<ThreadRow> cachedMyFavorites() =>
      cached(myListKey('favorites'), _decodeThreadRows) ?? const [];

  static List<ThreadRow> cachedMyLikes() =>
      cached(myListKey('likes'), _decodeThreadRows) ?? const [];

  static List<ThreadRow> cachedHistory() =>
      cached(myListKey('history'), _decodeThreadRows) ?? const [];

  static List<NotificationItem> cachedNotifications() =>
      cached(notificationsKey(), cachedNotificationsFromRaw) ?? const [];

  static List<ThreadRow> _decodeThreadRows(dynamic raw) =>
      asList(raw).map(ThreadRow.fromJson).toList();

  Future<Map<int, UserCard>> userCards(List<int> uids) async {
    final ids = uids.where((u) => u > 0).toSet().take(50).toList();
    if (ids.isEmpty) return {};
    return _decodeUserCards(await _cachedGet(
      userCardsKey(ids),
      '/user/cards/${ids.join(',')}',
    ));
  }

  Future<Map<String, dynamic>> userInfo(int uid) async =>
      asMap(await _cachedGet(userInfoKey(uid), '/user/$uid'));

  Future<List<ThreadRow>> userThreads(
    int uid, {
    int beforeTid = 0,
    int limit = 20,
  }) async =>
      _decodeThreadRows(await _cachedGet(
        userThreadsKey(uid, beforeTid: beforeTid, limit: limit),
        '/user/$uid/threads',
        queryParameters: {'before_tid': beforeTid, 'limit': limit},
      ));

  Future<List<ThreadRow>> myThreads() async =>
      _decodeThreadRows(await _cachedGet(myListKey('threads'), '/user/threads'));

  Future<List<ThreadRow>> myReplies() async =>
      _decodeThreadRows(await _cachedGet(myListKey('replies'), '/user/replies'));

  Future<List<ThreadRow>> myFavorites() async =>
      _decodeThreadRows(await _cachedGet(myListKey('favorites'), '/user/favorites'));

  Future<List<ThreadRow>> myLikes() async =>
      _decodeThreadRows(await _cachedGet(myListKey('likes'), '/user/likes'));

  Future<List<ThreadRow>> history() async =>
      _decodeThreadRows(await _cachedGet(myListKey('history'), '/user/history'));

  Future<void> clearHistory() async {
    await _api.delete('/user/history');
    await Utils.instance.removeMeta(myListKey('history'));
  }

  Future<void> updateProfile(Map<String, dynamic> payload) async =>
      await _api.put('/user/profile', data: payload);

  Future<void> updatePassword(String oldPassword, String newPassword) async =>
      await _api.put('/user/account/password',
          data: {'old_password': oldPassword, 'new_password': newPassword});

  Future<List<NotificationItem>> notifications() async =>
      cachedNotificationsFromRaw(await _cachedGet(
        notificationsKey(),
        '/user/notifications',
      ));

  static List<NotificationItem> cachedNotificationsFromRaw(dynamic raw) =>
      asList(asMap(raw)['list']).map(NotificationItem.fromJson).toList();

  Future<int> notifyUnread() async =>
      asInt(asMap(await _api.get('/user/notifications/unread'))['count']);

  /// 标记通知已读时同步修正缓存里的未读标记，避免下次离线打开又显示为未读。
  Future<void> notifyRead(int id) async {
    await _api.put('/user/notifications/$id/read');
    _patchCachedNotifications((item) {
      if (asInt(item['id']) == id) item['is_read'] = 1;
    });
  }

  Future<void> notifyReadAll() async {
    await _api.put('/user/notifications/read_all');
    _patchCachedNotifications((item) => item['is_read'] = 1);
  }

  void _patchCachedNotifications(void Function(Map<String, dynamic> item) patch) {
    final raw = Utils.instance.readMeta<dynamic>(notificationsKey(), (v) => v);
    if (raw is! Map<String, dynamic>) return;
    final patched = <dynamic>[];
    for (final entry in asList(raw['list'])) {
      if (entry is Map) {
        final item = Map<String, dynamic>.from(entry);
        patch(item);
        patched.add(item);
      } else {
        patched.add(entry);
      }
    }
    Utils.instance.writeMeta(notificationsKey(), {...raw, 'list': patched});
  }

  Future<void> like(String likeType, int itemId) async {
    await _api.post('/interact/like',
        data: {'like_type': likeType, 'item_id': itemId});
    if (asInt(likeType) == 1) {
      await Utils.instance.writeMeta(likeStatusKey(itemId), {'liked': true});
    }
  }

  Future<void> unlike(String likeType, int itemId) async {
    await _api.delete('/interact/like',
        data: {'like_type': likeType, 'item_id': itemId});
    if (asInt(likeType) == 1) {
      await Utils.instance.writeMeta(likeStatusKey(itemId), {'liked': false});
    }
  }

  Future<void> favorite(String favType, int itemId) async {
    await _api.post('/interact/favorite',
        data: {'fav_type': favType, 'item_id': itemId});
    await Utils.instance.removeMeta(myListKey('favorites'));
  }

  Future<void> unfavorite(String favType, int itemId) async {
    await _api.delete('/interact/favorite',
        data: {'fav_type': favType, 'item_id': itemId});
    await Utils.instance.removeMeta(myListKey('favorites'));
  }

  Future<void> report(int tid, {int pid = 0, String reason = ''}) async =>
      await _api.post('/interact/report',
          data: {'tid': tid, 'pid': pid, 'reason': reason});

  // ---------------- 搜索 ----------------

  Future<SearchResult> searchAll(
    String keyword, {
    int fid = 0,
    int beforeTid = 0,
    int limit = 20,
    String turnstileToken = '',
  }) async {
    return SearchResult.fromJson(await _api.get('/search',
        queryParameters: {
          'keyword': keyword,
          'fid': fid,
          'before_tid': beforeTid,
          'limit': limit,
        },
        headers: turnstileToken.isEmpty
            ? null
            : {'X-Turnstile-Token': turnstileToken}));
  }

  // ---------------- 留言板 ----------------

  Future<void> guestbookSubmit({
    required String contact,
    required String content,
    required String captchaId,
    required String captchaCode,
  }) async =>
      await _api.post('/guestbook/message', data: {
        'contact': contact,
        'content': content,
        'captcha_id': captchaId,
        'captcha_code': captchaCode,
      });

  // ---------------- 内容治理 ----------------

  Future<Map<String, dynamic>> moderationScope() async =>
      asMap(await _api.get('/moderation/scope'));

  Future<List<dynamic>> reports() async =>
      asList(asMap(await _api.get('/moderation/reports'))['list']);

  Future<void> handleReport(int id, int status) async =>
      await _api.put('/moderation/reports/$id/handle', data: {'status': status});

  Future<List<dynamic>> forumAudit() async =>
      asList(await _api.get('/moderation/forum-audit'));

  Future<void> updateForumAudit(int fid, bool enabled) async =>
      await _api.put('/moderation/forum-audit',
          data: {'fid': fid, 'audit_new_threads': enabled});

  Future<List<dynamic>> moderationThreads({int status = -1, int limit = 30}) async =>
      asList(asMap(await _api.get('/moderation/threads',
          queryParameters: {'status': status, 'limit': limit}))['list']);

  Future<void> auditThread(int tid, int status) async =>
      await _api.put('/moderation/threads/$tid/audit', data: {'status': status});

  Future<void> setThreadReadLevel(int tid, int level) async =>
      await _api.put('/moderation/threads/$tid/read-level',
          data: {'read_level': level});

  // ---------------- 管理后台 ----------------

  Future<List<dynamic>> adminUsers({String keyword = '', int page = 1, int limit = 30}) async =>
      asList(asMap(await _api.get('/admin/users',
          queryParameters: {'keyword': keyword, 'page': page, 'limit': limit}))['list']);

  Future<void> assignRole(int uid, String role, {int fid = 0}) async =>
      await _api.post('/admin/roles', data: {'uid': uid, 'role': role, 'fid': fid});

  Future<void> revokeRole(int uid, String role, {int fid = 0}) async =>
      await _api.delete('/admin/roles', queryParameters: {
        'uid': uid, 'role': role, 'fid': fid,
      });

  Future<void> adjustCredits(int uid, int delta, String remark) async =>
      await _api.put('/admin/users/$uid/credits',
          data: {'delta': delta, 'remark': remark});

  Future<void> setUserLevel(int uid, int level) async =>
      await _api.put('/admin/users/$uid/level', data: {'level': level});

  Future<List<dynamic>> loginRecords({int uid = 0, int limit = 30}) async =>
      asList(asMap(await _api.get('/admin/login-records',
          queryParameters: {'uid': uid, 'limit': limit}))['list']);

  Future<Map<String, dynamic>> siteSettings() async =>
      asMap(await _api.get('/admin/site-settings'));

  Future<void> updateSiteSettings(Map<String, dynamic> payload) async =>
      await _api.put('/admin/site-settings', data: payload);

  Future<Map<String, dynamic>> seoSettings() async =>
      asMap(await _api.get('/admin/seo-settings'));

  Future<void> updateSeoSettings(Map<String, dynamic> payload) async =>
      await _api.put('/admin/seo-settings', data: payload);

  Future<Map<String, dynamic>> forumStatus() async =>
      asMap(await _api.get('/admin/forum-status'));

  Future<void> updateForumStatus(Map<String, dynamic> payload) async =>
      await _api.put('/admin/forum-status', data: payload);

  Future<Map<String, dynamic>> dashboardSettings() async =>
      asMap(await _api.get('/admin/dashboard-settings'));

  Future<void> updateDashboardSettings(Map<String, dynamic> payload) async =>
      await _api.put('/admin/dashboard-settings', data: payload);

  Future<Map<String, dynamic>> userCacheSettings() async =>
      asMap(await _api.get('/admin/user-cache-settings'));

  Future<void> updateUserCacheSettings(Map<String, dynamic> payload) async =>
      await _api.put('/admin/user-cache-settings', data: payload);

  Future<void> clearUserCache() async => await _api.post('/admin/user-cache-clear');

  Future<Map<String, dynamic>> dashboardRefreshStatus() async =>
      asMap(await _api.get('/admin/dashboard-refresh'));

  Future<void> dashboardRefreshNow() async => await _api.post('/admin/dashboard-refresh');

  Future<Map<String, dynamic>> sitemapStatus() async =>
      asMap(await _api.get('/admin/sitemap-status'));

  Future<void> sitemapRefresh() async => await _api.post('/admin/sitemap-refresh');

  Future<List<dynamic>> guestbookMessages({int page = 1, int limit = 30}) async =>
      asList(asMap(await _api.get('/admin/guestbook/messages',
          queryParameters: {'page': page, 'limit': limit}))['list']);

  Future<void> guestbookMarkRead() async => await _api.put('/admin/guestbook/read');

  Future<void> guestbookDelete(List<int> ids) async =>
      await _api.delete('/admin/guestbook/messages', data: {'ids': ids});
}
