import '../core/format.dart';

/// 通用数据模型：字段与 go_bbs_DiscuzX /v1 返回对齐，兼容 Vue 前端的命名习惯。

class SiteInfo {
  final String siteName;
  final String siteDescription;
  final String siteLogo;
  final String siteTheme;
  final bool forumClosed;
  final bool registrationEnabled;
  final bool loginEnabled;
  final Map<String, dynamic> raw;

  const SiteInfo({
    this.siteName = 'DiscuzX 社区',
    this.siteDescription = '',
    this.siteLogo = '',
    this.siteTheme = 'default',
    this.forumClosed = false,
    this.registrationEnabled = true,
    this.loginEnabled = true,
    this.raw = const {},
  });

  factory SiteInfo.fromJson(dynamic v) {
    final m = asMap(v);
    return SiteInfo(
      siteName: asStr(m['site_name'], 'DiscuzX 社区'),
      siteDescription: asStr(m['site_description']),
      siteLogo: asStr(m['site_logo']),
      siteTheme: asStr(m['site_theme'], 'default'),
      forumClosed: asBool(m['forum_closed']),
      // 旧缓存缺少开关字段时按开启处理，避免网络异常时误报关闭。
      registrationEnabled: m.containsKey('registration_enabled')
          ? asBool(m['registration_enabled'])
          : true,
      loginEnabled:
          m.containsKey('login_enabled') ? asBool(m['login_enabled']) : true,
      raw: m,
    );
  }

  Map<String, dynamic> toJson() => raw;
}

class ForumStats {
  final int threads;
  final int posts;
  final int members;
  final int todayPosts;
  final int yesterdayPosts;
  final int newMembers;
  final String newestMember;
  final int onlineTotal;
  final int onlineMembers;
  final int onlineGuests;
  final int maxToday;
  final List<dynamic> hotTopics;
  final List<dynamic> announcements;
  final List<dynamic> onlineMembersList;

  const ForumStats({
    this.threads = 0,
    this.posts = 0,
    this.members = 0,
    this.todayPosts = 0,
    this.yesterdayPosts = 0,
    this.newMembers = 0,
    this.newestMember = '—',
    this.onlineTotal = 0,
    this.onlineMembers = 0,
    this.onlineGuests = 0,
    this.maxToday = 0,
    this.hotTopics = const [],
    this.announcements = const [],
    this.onlineMembersList = const [],
  });

  factory ForumStats.fromJson(dynamic v) {
    final m = asMap(v);
    final online = asMap(m['online']);
    return ForumStats(
      threads: asInt(m['threads']),
      posts: asInt(m['posts']),
      members: asInt(m['members']),
      todayPosts: asInt(m['today_posts']),
      yesterdayPosts: asInt(m['yesterday_posts']),
      newMembers: asInt(m['new_members']),
      newestMember: asStr(m['newest_member'], '—'),
      onlineTotal: asInt(online['total']),
      onlineMembers: asInt(online['members']),
      onlineGuests: asInt(online['guests']),
      maxToday: asInt(online['max_today']),
      hotTopics: asList(m['hot_topics']),
      announcements: asList(m['announcements']),
      onlineMembersList: asList(m['online_members']),
    );
  }
}

class ForumType {
  final int id;
  final String name;
  final int count;

  const ForumType({required this.id, required this.name, this.count = 0});

  factory ForumType.fromJson(dynamic v) {
    final m = asMap(v);
    return ForumType(
      id: asInt(m['typeid'] ?? m['id']),
      name: asStr(m['type_name'] ?? m['name']),
      count: asInt(m['count']),
    );
  }
}

class Forum {
  final int fid;
  final int parentFid;
  final String name;
  final String desc;
  final String rules;
  final int threads;
  final int posts;
  final int todayPosts;
  final List<String> moderators;
  final bool isContainer;
  final bool canAccess;
  final bool canPost;
  final bool canModerate;

  /// 版块可见范围：0 游客可见，1 登录用户可见，2 LV1+ 可见。
  final int viewScope;

  /// 看帖等级门槛（默认 1）。
  final int viewLevel;
  final int newThreadCount;
  final List<ForumType> types;
  final List<Forum> subforums;

  const Forum({
    required this.fid,
    this.parentFid = 0,
    this.name = '',
    this.desc = '',
    this.rules = '',
    this.threads = 0,
    this.posts = 0,
    this.todayPosts = 0,
    this.moderators = const [],
    this.isContainer = false,
    this.canAccess = true,
    this.canPost = true,
    this.canModerate = false,
    this.viewScope = 0,
    this.viewLevel = 1,
    this.newThreadCount = 0,
    this.types = const [],
    this.subforums = const [],
  });

  factory Forum.fromJson(dynamic v) {
    final m = asMap(v);
    final mods = asStr(m['moderators'])
        .split(RegExp(r'[,，;；、\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return Forum(
      fid: asInt(m['fid'] ?? m['id']),
      parentFid: asInt(m['parent_fid']),
      name: asStr(m['name']),
      desc: asStr(m['description'] ?? m['desc']),
      rules: asStr(m['rules']),
      threads: asInt(m['threads']),
      posts: asInt(m['posts']),
      todayPosts: asInt(m['today_posts']),
      moderators: mods,
      isContainer: asBool(m['is_container']),
      canAccess: m['can_access'] != false,
      canPost: m['can_post'] != false,
      canModerate: asBool(m['can_moderate']),
      viewScope: asInt(m['view_scope']),
      viewLevel: asInt(m['view_level'], 1),
      newThreadCount: asInt(m['new_thread_count']),
      types: asList(m['types']).map(ForumType.fromJson).toList(),
      subforums: asList(m['subforums']).map(Forum.fromJson).toList(),
    );
  }

  Forum copyWith({
    int? fid,
    int? parentFid,
    String? name,
    String? desc,
    String? rules,
    int? threads,
    int? posts,
    int? todayPosts,
    List<String>? moderators,
    bool? isContainer,
    bool? canAccess,
    bool? canPost,
    bool? canModerate,
    int? viewScope,
    int? viewLevel,
    int? newThreadCount,
    List<ForumType>? types,
    List<Forum>? subforums,
  }) =>
      Forum(
        fid: fid ?? this.fid,
        parentFid: parentFid ?? this.parentFid,
        name: name ?? this.name,
        desc: desc ?? this.desc,
        rules: rules ?? this.rules,
        threads: threads ?? this.threads,
        posts: posts ?? this.posts,
        todayPosts: todayPosts ?? this.todayPosts,
        moderators: moderators ?? this.moderators,
        isContainer: isContainer ?? this.isContainer,
        canAccess: canAccess ?? this.canAccess,
        canPost: canPost ?? this.canPost,
        canModerate: canModerate ?? this.canModerate,
        viewScope: viewScope ?? this.viewScope,
        viewLevel: viewLevel ?? this.viewLevel,
        newThreadCount: newThreadCount ?? this.newThreadCount,
        types: types ?? this.types,
        subforums: subforums ?? this.subforums,
      );
}

class ForumGroup {
  final int id;
  final String name;
  final List<Forum> forums;

  const ForumGroup({required this.id, required this.name, required this.forums});

  factory ForumGroup.fromJson(dynamic v, int index) {
    final m = asMap(v);
    return ForumGroup(
      id: asInt(m['group_id'] ?? m['id'], index + 1),
      name: asStr(m['name']),
      forums: asList(m['forums']).map(Forum.fromJson).toList(),
    );
  }
}

/// 与 Web 端 ForumSectionList 一致：只保留当前用户有权访问的版块与子版块。
/// 游客因此只会看到允许游客查看的版块，数量与登录后可能不同。
List<ForumGroup> visibleForumGroups(List<ForumGroup> groups) => groups
    .map(
      (g) => ForumGroup(
        id: g.id,
        name: g.name,
        forums: g.forums
            .where((f) => f.canAccess)
            .map(
              (f) => Forum(
                fid: f.fid,
                parentFid: f.parentFid,
                name: f.name,
                desc: f.desc,
                rules: f.rules,
                threads: f.threads,
                posts: f.posts,
                todayPosts: f.todayPosts,
                moderators: f.moderators,
                isContainer: f.isContainer,
                canAccess: f.canAccess,
                canPost: f.canPost,
                canModerate: f.canModerate,
                viewScope: f.viewScope,
                viewLevel: f.viewLevel,
                newThreadCount: f.newThreadCount,
                types: f.types,
                subforums: f.subforums.where((s) => s.canAccess).toList(),
              ),
            )
            .toList(),
      ),
    )
    .where((g) => g.forums.isNotEmpty)
    .toList();

/// 把后端的平铺版块列表还原为层级：只保留顶层入口，子版块挂在父级的
/// [Forum.subforums] 下由二级菜单展示，避免几十上百个子版块在目录页平铺。
List<ForumGroup> nestForumGroups(List<ForumGroup> groups) => groups
    .map((g) => ForumGroup(
          id: g.id,
          name: g.name,
          forums: nestForumForums(g.forums),
        ))
    .toList();

List<Forum> nestForumForums(List<Forum> flat) {
  if (flat.isEmpty) return const [];
  final byId = <int, Forum>{};
  final parentOf = <int, int>{};
  final childrenOf = <int, Set<int>>{};

  void register(Forum f, {int? inferredParent}) {
    final prev = byId[f.fid];
    if (prev == null || (prev.subforums.isEmpty && f.subforums.isNotEmpty)) {
      byId[f.fid] = f;
    }
    final parent = f.parentFid > 0 ? f.parentFid : inferredParent;
    if (parent != null && parent > 0 && parent != f.fid) {
      parentOf[f.fid] = parent;
      childrenOf.putIfAbsent(parent, () => <int>{}).add(f.fid);
    }
    for (final sub in f.subforums) {
      register(sub, inferredParent: f.fid);
    }
  }

  for (final f in flat) {
    register(f);
  }

  Forum build(int fid, Set<int> ancestors) {
    final forum = byId[fid]!;
    final kids = <Forum>[];
    for (final cid in childrenOf[fid] ?? const <int>{}) {
      if (ancestors.contains(cid) || !byId.containsKey(cid)) continue;
      kids.add(build(cid, {...ancestors, cid}));
    }
    // 优先使用容器自带 subforums 的顺序（对应后端 display_order）。
    final subOrder = [for (final s in forum.subforums) s.fid];
    kids.sort((a, b) {
      final ia = subOrder.indexOf(a.fid);
      final ib = subOrder.indexOf(b.fid);
      if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
      if (ia >= 0) return -1;
      if (ib >= 0) return 1;
      return 0;
    });
    final visibleKids = kids.where((k) => k.canAccess).toList();
    return forum.copyWith(
      isContainer: forum.isContainer || visibleKids.isNotEmpty,
      subforums: visibleKids,
    );
  }

  final seen = <int>{};
  final roots = <Forum>[];
  for (final f in flat) {
    final parent = parentOf[f.fid];
    if (parent != null && byId.containsKey(parent)) continue;
    if (!seen.add(f.fid)) continue;
    roots.add(build(f.fid, {f.fid}));
  }
  // 补上仅出现在 subforums 里、没有平铺在分组中的顶层板块。
  for (final entry in byId.entries) {
    final parent = parentOf[entry.key];
    if (parent != null && byId.containsKey(parent)) continue;
    if (!seen.add(entry.key)) continue;
    roots.add(build(entry.key, {entry.key}));
  }
  return roots;
}

List<ForumGroup> forumGroupsFromJson(dynamic raw) => asList(raw).asMap().entries
    .map((e) => ForumGroup.fromJson(e.value, e.key))
    .toList();

/// 在缓存的版块树中按 fid 查找版块（含子版块）。
Forum? findForumInGroups(List<ForumGroup> groups, int fid) {
  Forum? walk(Forum f) {
    if (f.fid == fid) return f;
    for (final sub in f.subforums) {
      final hit = walk(sub);
      if (hit != null) return hit;
    }
    return null;
  }

  for (final group in groups) {
    for (final forum in group.forums) {
      final hit = walk(forum);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// 首页轮播图：来自 /forum/dashboard/images，点击跳转到对应主题。
class BannerItem {
  final int tid;
  final int fid;
  final String title;
  final String url;

  const BannerItem({
    required this.tid,
    this.fid = 0,
    this.title = '',
    this.url = '',
  });

  factory BannerItem.fromJson(dynamic v) {
    final m = asMap(v);
    return BannerItem(
      tid: asInt(m['tid']),
      fid: asInt(m['fid']),
      title: asStr(m['title']),
      url: asStr(m['url']),
    );
  }
}

class ThreadRow {
  final int tid;
  final int fid;
  final int typeid;
  final String typeName;
  final String title;
  final int authorUid;
  final String author;
  final int replies;
  final int views;
  final int likes;
  final dynamic dateline;
  final dynamic lastpost;
  final int displayorder;
  final int digest;
  final bool isNew;
  final String icon;
  final bool isPoll;
  final String contentHtml;

  const ThreadRow({
    required this.tid,
    this.fid = 0,
    this.typeid = 0,
    this.typeName = '',
    this.title = '',
    this.authorUid = 0,
    this.author = '',
    this.replies = 0,
    this.views = 0,
    this.likes = 0,
    this.dateline,
    this.lastpost,
    this.displayorder = 0,
    this.digest = 0,
    this.isNew = false,
    this.icon = '',
    this.isPoll = false,
    this.contentHtml = '',
  });

  bool get pinned => displayorder > 0;
  bool get essence => digest > 0;

  factory ThreadRow.fromJson(dynamic v) {
    final m = asMap(v);
    return ThreadRow(
      tid: asInt(m['tid'] ?? m['id']),
      fid: asInt(m['fid']),
      typeid: asInt(m['typeid']),
      typeName: asStr(m['type_name']),
      title: asStr(m['title']),
      authorUid: asInt(m['author_uid']),
      author: asStr(m['author_name'] ?? m['author'] ?? m['lastposter']),
      replies: asInt(m['replies']),
      views: asInt(m['views']),
      likes: asInt(m['likes']),
      dateline: m['dateline'],
      lastpost: m['lastpost'],
      displayorder: asInt(m['displayorder']),
      digest: asInt(m['digest']),
      isNew: asBool(m['is_new']),
      icon: asStr(m['icon']),
      isPoll: asBool(m['is_poll']),
      contentHtml: asStr(m['content_html']),
    );
  }
}

class Post {
  final int pid;
  final int position;
  final int authorUid;
  final String authorName;
  final dynamic dateline;
  final String subject;
  final String contentHtml;
  final bool hidden;
  final int likes;

  const Post({
    required this.pid,
    this.position = 0,
    this.authorUid = 0,
    this.authorName = '',
    this.dateline,
    this.subject = '',
    this.contentHtml = '',
    this.hidden = false,
    this.likes = 0,
  });

  factory Post.fromJson(dynamic v) {
    final m = asMap(v);
    return Post(
      pid: asInt(m['pid']),
      position: asInt(m['position']),
      authorUid: asInt(m['author_uid'] ?? asMap(m['author'])['uid']),
      authorName: asStr(
        m['author_name'] ?? asMap(m['author'])['username'],
      ),
      dateline: m['dateline'],
      subject: asStr(m['subject']),
      contentHtml: asBool(m['hidden']) ? '' : asStr(m['content_html']),
      hidden: asBool(m['hidden']),
      likes: asInt(m['likes']),
    );
  }
}

class Attachment {
  final int id;
  final int pid;
  final String name;
  final String url;
  final String md5;
  final String bucket;

  const Attachment({
    required this.id,
    this.pid = 0,
    this.name = '',
    this.url = '',
    this.md5 = '',
    this.bucket = '',
  });

  factory Attachment.fromJson(dynamic v) {
    final m = asMap(v);
    return Attachment(
      id: asInt(m['id']),
      pid: asInt(m['pid']),
      name: asStr(m['name']),
      url: asStr(m['url']),
      md5: asStr(m['md5']),
      bucket: asStr(m['bucket']),
    );
  }
}

class ThreadDetail {
  final ThreadRow info;
  final List<Post> posts;
  final List<Attachment> attachments;
  final int total;
  final int page;
  final int pageCount;
  final bool canPost;
  final bool onlyAuthor;
  final bool onlyAuthorVisible;

  const ThreadDetail({
    required this.info,
    this.posts = const [],
    this.attachments = const [],
    this.total = 0,
    this.page = 1,
    this.pageCount = 1,
    this.canPost = true,
    this.onlyAuthor = false,
    this.onlyAuthorVisible = true,
  });

  factory ThreadDetail.fromJson(dynamic v) {
    final m = asMap(v);
    return ThreadDetail(
      info: ThreadRow.fromJson({
        ...asMap(m['thread']),
        'content_html': asMap(m['thread'])['content_html'] ?? '',
      }),
      posts: asList(m['posts']).map(Post.fromJson).toList(),
      attachments: asList(m['attachments']).map(Attachment.fromJson).toList(),
      total: asInt(m['total']),
      page: asInt(m['page'], 1),
      pageCount: asInt(m['pageCount'], 1),
      canPost: m['can_post'] != false,
      onlyAuthor: asBool(m['only_author']),
      onlyAuthorVisible: m['only_author_visible'] != false,
    );
  }
}

class ThreadPage {
  final List<ThreadRow> list;
  final bool hasMore;

  const ThreadPage({this.list = const [], this.hasMore = false});

  factory ThreadPage.fromJson(dynamic v) {
    final m = asMap(v);
    return ThreadPage(
      list: asList(m['list']).map(ThreadRow.fromJson).toList(),
      hasMore: asBool(m['has_more']),
    );
  }
}

class UserProfile {
  final int uid;
  final String username;
  final String groupName;
  final int credits;
  final String avatarUrl;
  final String email;
  final String readme;
  final String theme;
  final int level;
  final bool isAdmin;
  final bool isSuperAdmin;
  final bool isModerator;
  final bool isSuperModerator;
  final bool canManageReports;
  final List<int> moderatorFids;
  final Map<String, dynamic> raw;

  const UserProfile({
    this.uid = 0,
    this.username = '',
    this.groupName = '',
    this.credits = 0,
    this.avatarUrl = '',
    this.email = '',
    this.readme = '',
    this.theme = '',
    this.level = 1,
    this.isAdmin = false,
    this.isSuperAdmin = false,
    this.isModerator = false,
    this.isSuperModerator = false,
    this.canManageReports = false,
    this.moderatorFids = const [],
    this.raw = const {},
  });

  bool get canAccessAdmin => isAdmin || isSuperAdmin;
  bool get canAccessModeration => canManageReports;

  factory UserProfile.fromJson(dynamic v) {
    final m = asMap(v);
    return UserProfile(
      uid: asInt(m['uid']),
      username: asStr(m['username']),
      groupName: asStr(m['group_name']),
      credits: asInt(m['credits']),
      avatarUrl: asStr(m['avatar_url']),
      email: asStr(m['email']),
      readme: asStr(m['readme'] ?? m['bio']),
      theme: asStr(m['theme']),
      level: asInt(m['level'], 1),
      isAdmin: asBool(m['is_admin']),
      isSuperAdmin: asBool(m['is_super_admin']),
      isModerator: asBool(m['is_moderator']),
      isSuperModerator: asBool(m['is_super_moderator']),
      canManageReports: asBool(m['can_manage_reports']),
      moderatorFids: asList(m['moderator_fids']).map((e) => asInt(e)).toList(),
      raw: m,
    );
  }
}

class UserCard {
  final int uid;
  final String username;
  final String avatarUrl;
  final String groupName;
  final int credits;
  final int level;
  final String levelName;
  final int threads;
  final int posts;

  const UserCard({
    required this.uid,
    this.username = '',
    this.avatarUrl = '',
    this.groupName = '会员',
    this.credits = 0,
    this.level = 1,
    this.levelName = '',
    this.threads = 0,
    this.posts = 0,
  });

  factory UserCard.fromJson(dynamic v) {
    final m = asMap(v);
    return UserCard(
      uid: asInt(m['uid']),
      username: asStr(m['username']),
      avatarUrl: asStr(m['avatar_url']),
      groupName: asStr(m['group_name'], '会员'),
      credits: asInt(m['credits']),
      level: asInt(m['level'], 1),
      levelName: asStr(m['level_name']),
      threads: asInt(m['threads']),
      posts: asInt(m['posts']),
    );
  }
}

class CaptchaData {
  final String id;
  final String image;

  const CaptchaData({this.id = '', this.image = ''});

  factory CaptchaData.fromJson(dynamic v) {
    final m = asMap(v);
    return CaptchaData(
      id: asStr(m['captcha_id']),
      image: asStr(m['image']),
    );
  }
}

class NotificationItem {
  final int id;
  final String type;
  final int actorUid;
  final String actorName;
  final String actorAvatar;
  final String content;
  final bool isRead;
  final dynamic dateline;

  const NotificationItem({
    required this.id,
    this.type = '',
    this.actorUid = 0,
    this.actorName = '',
    this.actorAvatar = '',
    this.content = '',
    this.isRead = false,
    this.dateline,
  });

  factory NotificationItem.fromJson(dynamic v) {
    final m = asMap(v);
    return NotificationItem(
      id: asInt(m['id']),
      type: asStr(m['type']),
      actorUid: asInt(m['actor_uid']),
      actorName: asStr(m['actor_name']),
      actorAvatar: asStr(m['actor_avatar']),
      content: asStr(m['content']),
      isRead: asBool(m['is_read']),
      dateline: m['dateline'],
    );
  }
}

class SearchResult {
  final List<ThreadRow> list;
  final bool hasMore;

  const SearchResult({this.list = const [], this.hasMore = false});

  factory SearchResult.fromJson(dynamic v) {
    final m = asMap(v);
    final raw = m.containsKey('list')
        ? asList(m['list'])
        : (m.containsKey('threads') ? asList(m['threads']) : asList(v));
    return SearchResult(
      list: raw.map(ThreadRow.fromJson).toList(),
      hasMore: asBool(m['has_more']),
    );
  }
}
