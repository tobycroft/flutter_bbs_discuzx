import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../state/favorite_forums.dart';
import '../widgets/common.dart';
import '../widgets/forum_tile.dart';

/// 版块二级菜单：展示某个父版块下的子版块，支持继续进入更深层级与长按收藏。
class ForumSubmenuScreen extends ConsumerWidget {
  const ForumSubmenuScreen({super.key, required this.forum});

  final Forum forum;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final favorited = ref
        .watch(favoriteForumsProvider)
        .any((e) => e.fid == forum.fid);
    return Scaffold(
      appBar: AppBar(
        title: Text(forum.name),
        actions: [
          IconButton(
            tooltip: favorited ? '取消收藏' : '收藏此版块',
            icon: Icon(
              favorited ? Icons.star_rounded : Icons.star_outline_rounded,
              color: favorited ? scheme.primary : null,
            ),
            onPressed: () async {
              final added = await ref
                  .read(favoriteForumsProvider.notifier)
                  .toggle(FavoriteForum(
                    fid: forum.fid,
                    name: forum.name,
                    hasSubforums: forum.subforums.isNotEmpty,
                  ));
              if (context.mounted) {
                showToast(context, added ? '已加入「我的收藏」' : '已取消收藏');
              }
            },
          ),
        ],
      ),
      body: forum.subforums.isEmpty
          ? const EmptyState(message: '暂无子版块')
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    '${forum.subforums.length} 个子版块 · 长按可收藏',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                ),
                ...forum.subforums.map(
                  (sub) => ForumTile(
                    forum: sub,
                    groupName: forum.name,
                    onOpenSubmenu: openForumSubmenu,
                  ),
                ),
              ],
            ),
    );
  }
}
