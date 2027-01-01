import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../../state/favorite_forums.dart';
import '../widgets/common.dart';
import '../widgets/forum_tile.dart';

/// 版块目录：仅展示版块与「我的收藏」两个标签。
/// 后端平铺返回的子版块会先归并成层级，通过二级菜单逐步进入；
/// 长按任意版块即可加入/移出本地收藏。
class ForumDirectoryScreen extends ConsumerStatefulWidget {
  const ForumDirectoryScreen({super.key, this.initialTab = 0});

  /// 0 = 版块，1 = 我的收藏
  final int initialTab;

  @override
  ConsumerState<ForumDirectoryScreen> createState() => _ForumDirectoryScreenState();
}

class _ForumDirectoryScreenState extends ConsumerState<ForumDirectoryScreen>
    with SingleTickerProviderStateMixin {
  late final AppRepository _repo;
  late final TabController _tabs;
  List<ForumGroup> _groups =
      nestForumGroups(visibleForumGroups(AppRepository.cachedTree()));
  bool _loading = true;
  bool _updating = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _tabs = TabController(length: 2, vsync: this);
    if (widget.initialTab == 1) _tabs.index = 1;
    _loading = _groups.isEmpty;
    _load(silent: !_loading);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    setState(() {
      _updating = true;
      _loading = !silent && _groups.isEmpty;
      _error = null;
    });
    try {
      final groups = await _repo.tree();
      if (!mounted) return;
      setState(() {
        _groups = nestForumGroups(visibleForumGroups(groups));
        _loading = false;
        _updating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_groups.isEmpty) _error = '$e';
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
    ref.watch(favoriteForumsProvider);
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.isLogin != next.isLogin) {
        _load(silent: _groups.isNotEmpty);
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('版块'),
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
            Tab(text: '我的收藏'),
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
                          _forumTab(scheme),
                          _favoritesTab(scheme),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _forumTab(ColorScheme scheme) => RefreshIndicator(
        onRefresh: _load,
        child: _groups.isEmpty
            ? const EmptyState(message: '暂无版块')
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  for (final group in _groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: Row(
                        children: [
                          Icon(Icons.folder_open_rounded,
                              size: 18, color: scheme.primary),
                          const SizedBox(width: 6),
                          Text(group.name,
                              style: Theme.of(context).textTheme.titleSmall),
                        ],
                      ),
                    ),
                    ...group.forums.map(
                      (f) => ForumTile(forum: f, groupName: group.name),
                    ),
                  ],
                ],
              ),
      );

  Widget _favoritesTab(ColorScheme scheme) {
    final favorites = ref.watch(favoriteForumsProvider);
    final live = <int, Forum>{};
    final groupOf = <int, String>{};
    for (final group in _groups) {
      for (final forum in group.forums) {
        _collectForums(forum, group.name, live, groupOf);
      }
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: favorites.isEmpty
          ? const EmptyState(message: '暂无收藏 · 在「版块」长按版块即可加入')
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text('长按条目可取消收藏',
                      style:
                          TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
                for (final fav in favorites)
                  if (live[fav.fid] case final forum?)
                    ForumTile(
                      forum: forum,
                      groupName: groupOf[forum.fid] ?? fav.groupName,
                    )
                  else
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: Icon(Icons.star_rounded, color: scheme.primary),
                        title: Text(fav.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: fav.groupName == null
                            ? null
                            : Text(fav.groupName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant)),
                        trailing: IconButton(
                          tooltip: '取消收藏',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () =>
                              ref.read(favoriteForumsProvider.notifier).remove(fav.fid),
                        ),
                        onTap: () => context.push('/forum/${fav.fid}'),
                        onLongPress: () =>
                            ref.read(favoriteForumsProvider.notifier).remove(fav.fid),
                      ),
                    ),
              ],
            ),
    );
  }

  void _collectForums(
    Forum forum,
    String groupName,
    Map<int, Forum> live,
    Map<int, String> groupOf,
  ) {
    live[forum.fid] = forum;
    groupOf[forum.fid] = groupName;
    for (final sub in forum.subforums) {
      _collectForums(sub, groupName, live, groupOf);
    }
  }
}
