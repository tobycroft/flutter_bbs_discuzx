import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../widgets/common.dart';

class ForumDirectoryScreen extends ConsumerStatefulWidget {
  const ForumDirectoryScreen({super.key});

  @override
  ConsumerState<ForumDirectoryScreen> createState() => _ForumDirectoryScreenState();
}

class _ForumDirectoryScreenState extends ConsumerState<ForumDirectoryScreen>
    with SingleTickerProviderStateMixin {
  late final AppRepository _repo;
  late final TabController _tabs;
  List<ForumGroup> _groups = visibleForumGroups(AppRepository.cachedTree());
  List<ThreadRow> _latest = AppRepository.cachedDashboardThreads();
  List<ThreadRow> _replies = AppRepository.cachedDashboardReplies();
  List<ThreadRow> _hot = AppRepository.cachedDashboardHot();
  bool _loading = true;
  bool _updating = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _tabs = TabController(length: 4, vsync: this);
    // 首帧直接展示缓存版块与标签内容，再后台拉取最新数据回填。
    _loading = _groups.isEmpty &&
        _latest.isEmpty &&
        _replies.isEmpty &&
        _hot.isEmpty;
    _load(silent: !_loading);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool get _hasCachedContent =>
      _groups.isNotEmpty ||
      _latest.isNotEmpty ||
      _replies.isNotEmpty ||
      _hot.isNotEmpty;

  Future<void> _load({bool silent = false}) async {
    setState(() {
      _updating = true;
      _loading = !silent && !_hasCachedContent;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.tree(),
        _repo.dashboardThreads(),
        _repo.dashboardReplies(),
        _repo.dashboardHot(),
      ]);
      if (!mounted) return;
      setState(() {
        _groups = visibleForumGroups(results[0] as List<ForumGroup>);
        _latest = results[1] as List<ThreadRow>;
        _replies = results[2] as List<ThreadRow>;
        _hot = results[3] as List<ThreadRow>;
        _loading = false;
        _updating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // 有本地缓存时保留缓存内容，不因后台刷新失败而整页报错。
        if (!_hasCachedContent) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  Future<void> _markAllRead() async {
    try {
      await _repo.markAllRead();
      if (mounted) showToast(context, '已清除所有新帖提示');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.isLogin != next.isLogin) {
        _load(silent: _hasCachedContent);
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('版块与动态'),
        actions: [
          if (ref.watch(authProvider).isLogin)
            IconButton(
              tooltip: '全部已读',
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _markAllRead,
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '版块'),
            Tab(text: '最新'),
            Tab(text: '回复'),
            Tab(text: '热门'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_updating) const DataUpdatingBanner(),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                    ? ErrorView(message: _error!, onRetry: _load)
                    : TabBarView(
                        controller: _tabs,
                        children: [
                          RefreshIndicator(
                            onRefresh: _load,
                            child: _groups.isEmpty
                                ? const EmptyState(message: '暂无版块')
                                : ListView(
                                    padding: const EdgeInsets.only(bottom: 24),
                                    children: _groups.map((g) => _groupCard(g, scheme)).toList(),
                                  ),
                          ),
                          _threadTab(_latest),
                          _threadTab(_replies),
                          _threadTab(_hot),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _threadTab(List<ThreadRow> list) => RefreshIndicator(
        onRefresh: _load,
        child: list.isEmpty
            ? const EmptyState(message: '暂无主题')
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => ThreadTile(thread: list[i]),
              ),
      );

  Widget _groupCard(ForumGroup group, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            children: [
              Icon(Icons.folder_open_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Text(group.name, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
        ...group.forums.map((f) => _forumTile(f, scheme, 0)),
      ],
    );
  }

  Widget _forumTile(Forum forum, ColorScheme scheme, int depth) {
    final hasSubs = forum.subforums.isNotEmpty;
    return Card(
      margin: EdgeInsets.fromLTRB(12 + depth * 12, 4, 12, 4),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            leading: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                forum.name.isEmpty ? '版' : forum.name.substring(0, 1),
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer),
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(forum.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                if (forum.newThreadCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: scheme.error,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text('${forum.newThreadCount}',
                        style: const TextStyle(fontSize: 10, color: Colors.white)),
                  ),
              ],
            ),
            subtitle: Text(
              '${formatCount(forum.threads)} 主题 · ${formatCount(forum.posts)} 帖子'
              '${forum.moderators.isNotEmpty ? ' · 版主: ${forum.moderators.join("、")}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
            trailing: forum.isContainer && hasSubs
                ? const Icon(Icons.expand_more_rounded)
                : const Icon(Icons.chevron_right_rounded),
            onTap: () {
              if (forum.isContainer && hasSubs) {
                _showSubforums(forum, scheme);
              } else {
                context.push('/forum/${forum.fid}');
              }
            },
          ),
          if (forum.desc.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(62, 0, 12, 8),
              child: Text(forum.desc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }

  void _showSubforums(Forum forum, ColorScheme scheme) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(forum.name, style: Theme.of(context).textTheme.titleMedium),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: forum.subforums
                    .map((sub) => ListTile(
                          title: Text(sub.name),
                          subtitle: Text('${formatCount(sub.threads)} 主题'),
                          trailing: sub.newThreadCount > 0
                              ? Text('${sub.newThreadCount} 新',
                                  style: TextStyle(fontSize: 11, color: scheme.error))
                              : null,
                          onTap: () {
                            Navigator.pop(context);
                            context.push('/forum/${sub.fid}');
                          },
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
