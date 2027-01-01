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
    final key = '$path?${queryParameters ?? const <String, dynamic>{}}';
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

  /// 版块详情页首屏主题列表缓存（默认排序与筛选）。
  static ThreadPage? cachedForumThreads(
    int fid, {
    String order = 'lastpost',
    int typeid = 0,
    int digest = 0,
  }) =>
      Utils.instance.readMeta(
        'forum_threads_${fid}_${order}_${typeid}_$digest',
        ThreadPage.fromJson,
      );

  static List<ThreadRow> _threadRows(dynamic raw) =>
      asList(raw).map(ThreadRow.fromJson).toList();

  /// 进入 APP 后并发刷新首页与版块目录的全部首屏数据，结果写入本地缓存。
  /// 单项失败不影响其余请求；与页面自身的刷新共享并发请求。
  static Future<void> prefetchHomeAndForums(AppRepository repo) =>
      Future.wait<void>([
        _ignore(repo.site()),
        _ignore(repo.dashboardImages()),
        _ignore(repo.latestThreads(limit: 20)),
        _ignore(repo.tree()),
        _ignore(repo.dashboardThreads()),
        _ignore(repo.dashboardReplies()),
        _ignore(repo.dashboardHot()),
      ]);

  static Future<void> _ignore(Future<dynamic> future) async {
    try {
      await future;
    } catch (_) {
      // 单个接口失败时保留已有缓存，页面仍可正常展示。
    }
  }

  Future<SiteInfo> site() async {
    final raw = await _getOnce('/forum/site');
    await Utils.instance.writeMeta('site_info', raw);
    return SiteInfo.fromJson(raw);
  }

  Future<ForumStats> stats() async => ForumStats.fromJson(await _api.get('/forum/stats'));

  Future<List<ForumGroup>> tree() async {
    final list = asList(await _getOnce('/forum/tree'));
    await Utils.instance.writeMeta('forum_tree', list);
    return forumGroupsFromJson(list);
  }

  Future<List<ThreadRow>> dashboardThreads() async {
    final list = asList(await _getOnce('/forum/dashboard/threads'));
    await Utils.instance.writeMeta('dashboard_threads', list);
    return list.map(ThreadRow.fromJson).toList();
  }

  Future<List<ThreadRow>> dashboardReplies() async {
    final list = asList(await _getOnce('/forum/dashboard/replies'));
    await Utils.instance.writeMeta('dashboard_replies', list);
    return list.map(ThreadRow.fromJson).toList();
  }

  Future<List<ThreadRow>> dashboardHot() async {
    final list = asList(await _getOnce('/forum/dashboard/hot'));
    await Utils.instance.writeMeta('dashboard_hot', list);
    return list.map(ThreadRow.fromJson).toList();
  }

  Future<List<BannerItem>> dashboardImages() async {
    final list = asList(await _getOnce('/forum/dashboard/images'));
    await Utils.instance.writeMeta('banners', list);
    return list.map(BannerItem.fromJson).toList();
  }

  /// 全站新贴游标分页，供首页无限滚动加载。
  Future<ThreadPage> latestThreads({
    String beforeDateline = '',
    int beforeTid = 0,
    int limit = 20,
  }) async {
    final raw = asMap(await _getOnce('/forum/latest-threads',
        queryParameters: {
          if (beforeDateline.isNotEmpty) 'before_dateline': beforeDateline,
          if (beforeTid > 0) 'before_tid': beforeTid,
          'limit': limit,
        }));
    if (beforeDateline.isEmpty && beforeTid == 0) {
      await Utils.instance.writeMeta('latest_threads_$limit', raw);
    }
    return ThreadPage.fromJson(raw);
  }

  Future<Map<int, Map<String, dynamic>>> latestPosts() async {
    final raw = asMap(await _api.get('/forum/latest-posts'));
    return raw.map((key, value) => MapEntry(asInt(key), asMap(value)));
  }

  Future<Forum> forumDetail(int fid) async {
    final raw = await _api.get('/forum/$fid');
    await Utils.instance.writeMeta('forum_$fid', raw);
    return Forum.fromJson(raw);
  }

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
    final raw = asMap(await _getOnce('/forum/$fid/threads', queryParameters: query));
    if (cursor.isEmpty && beforeTid == 0) {
      await Utils.instance.writeMeta(
        'forum_threads_${fid}_${order}_${typeid}_$digest',
        raw,
      );
    }
    return ThreadPage.fromJson(raw);
  }

  Future<void> markForumRead(int fid) async => await _api.post('/forum/$fid/read');
  Future<void> markAllRead() async => await _api.post('/forum/read-all');

  // ---------------- 主题 ----------------

  Future<ThreadDetail> threadDetail(
    int tid, {
    int page = 1,
    int limit = 20,
    bool authorOnly = false,
  }) async {
    final path = authorOnly ? '/thread/$tid/author-posts' : '/thread/$tid';
    return ThreadDetail.fromJson(
      await _api.get(path, queryParameters: {'page': page, 'limit': limit}),
    );
  }

  Future<Map<String, dynamic>> threadPermission(int tid) async =>
      asMap(await _api.get('/thread/$tid/permission'));

  Future<Map<String, dynamic>> createThread({
    required int fid,
    required String title,
    required String content,
    int typeid = 0,
    String? contentHtml,
  }) async {
    return asMap(await _api.post('/thread', data: {
      'fid': fid,
      'title': title,
      'typeid': typeid,
      'content': content,
      'content_html': ?contentHtml,
    }));
  }

  Future<void> replyThread(int tid, String content) async {
    await _api.post('/thread/$tid/reply', data: {'content': content});
  }

  Future<void> updateThread(int tid, {String? title, String? content}) async {
    await _api.put('/thread/$tid', data: {
      'title': ?title,
      'content': ?content,
    });
  }

  Future<void> deleteThread(int tid) async => await _api.delete('/thread/$tid');

  Future<void> setDisplayOrder(int tid, int level) async =>
      await _api.put('/thread/$tid/displayorder', data: {'level': level});

  Future<void> setDigest(int tid, int level) async =>
      await _api.put('/thread/$tid/digest', data: {'level': level});

  Future<void> setThreadIcon(int tid, String icon) async =>
      await _api.put('/thread/$tid/icon', data: {'icon': icon});

  Future<void> moveThread(int tid, int fid) async =>
      await _api.put('/thread/$tid/move', data: {'fid': fid});

  // ---------------- 用户与互动 ----------------

  Future<UserProfile> profile() async =>
      UserProfile.fromJson(await _api.get('/user/profile'));

  Future<Map<int, UserCard>> userCards(List<int> uids) async {
    final ids = uids.where((u) => u > 0).toSet().take(50).toList();
    if (ids.isEmpty) return {};
    final raw = asMap(await _api.get('/user/cards/${ids.join(',')}'));
    return raw.map((key, value) => MapEntry(asInt(key), UserCard.fromJson(value)));
  }

  Future<Map<String, dynamic>> userInfo(int uid) async =>
      asMap(await _api.get('/user/$uid'));

  Future<List<ThreadRow>> userThreads(int uid, {int beforeTid = 0, int limit = 20}) async =>
      asList(await _api.get('/user/$uid/threads',
              queryParameters: {'before_tid': beforeTid, 'limit': limit}))
          .map(ThreadRow.fromJson)
          .toList();

  Future<List<ThreadRow>> myThreads() async =>
      asList(await _api.get('/user/threads')).map(ThreadRow.fromJson).toList();

  Future<List<ThreadRow>> myReplies() async =>
      asList(await _api.get('/user/replies')).map(ThreadRow.fromJson).toList();

  Future<List<ThreadRow>> myFavorites() async =>
      asList(await _api.get('/user/favorites')).map(ThreadRow.fromJson).toList();

  Future<List<ThreadRow>> history() async =>
      asList(await _api.get('/user/history')).map(ThreadRow.fromJson).toList();

  Future<void> clearHistory() async => await _api.delete('/user/history');

  Future<void> updateProfile(Map<String, dynamic> payload) async =>
      await _api.put('/user/profile', data: payload);

  Future<void> updatePassword(String oldPassword, String newPassword) async =>
      await _api.put('/user/account/password',
          data: {'old_password': oldPassword, 'new_password': newPassword});

  Future<List<NotificationItem>> notifications() async =>
      asList(asMap(await _api.get('/user/notifications'))['list'])
          .map(NotificationItem.fromJson)
          .toList();

  Future<int> notifyUnread() async =>
      asInt(asMap(await _api.get('/user/notifications/unread'))['count']);

  Future<void> notifyRead(int id) async => await _api.put('/user/notifications/$id/read');
  Future<void> notifyReadAll() async => await _api.put('/user/notifications/read_all');

  Future<void> like(String likeType, int itemId) async =>
      await _api.post('/interact/like',
          data: {'like_type': likeType, 'item_id': itemId});

  Future<void> unlike(String likeType, int itemId) async =>
      await _api.delete('/interact/like',
          data: {'like_type': likeType, 'item_id': itemId});

  Future<void> favorite(String favType, int itemId) async =>
      await _api.post('/interact/favorite',
          data: {'fav_type': favType, 'item_id': itemId});

  Future<void> unfavorite(String favType, int itemId) async =>
      await _api.delete('/interact/favorite',
          data: {'fav_type': favType, 'item_id': itemId});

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
