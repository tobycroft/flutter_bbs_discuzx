import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../state/favorite_forums.dart';
import 'common.dart';

/// 打开版块的二级菜单（子版块列表），支持继续向下进入。
void openForumSubmenu(BuildContext context, Forum forum) {
  context.push('/forums/submenu', extra: forum);
}

/// 通用版块条目：有子版块时点击进二级菜单，否则进版块详情；
/// 长按切换「我的收藏」（纯前端本地保存）。
class ForumTile extends ConsumerWidget {
  const ForumTile({
    super.key,
    required this.forum,
    this.groupName,
    this.onOpenSubmenu,
  });

  final Forum forum;
  final String? groupName;
  final void Function(BuildContext context, Forum forum)? onOpenSubmenu;

  bool get _hasSubforums => forum.subforums.isNotEmpty;

  Future<void> _toggleFavorite(BuildContext context, WidgetRef ref) async {
    final added = await ref.read(favoriteForumsProvider.notifier).toggle(
          FavoriteForum(
            fid: forum.fid,
            name: forum.name,
            groupName: groupName,
            hasSubforums: _hasSubforums,
          ),
        );
    if (context.mounted) {
      showToast(context, added ? '已加入「我的收藏」' : '已取消收藏');
    }
  }

  void _open(BuildContext context) {
    if (_hasSubforums) {
      final handler = onOpenSubmenu;
      if (handler != null) {
        handler(context, forum);
      } else {
        openForumSubmenu(context, forum);
      }
    } else {
      context.push('/forum/${forum.fid}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final favorited = ref
        .watch(favoriteForumsProvider)
        .any((e) => e.fid == forum.fid);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
            if (favorited) ...[
              const SizedBox(width: 6),
              Icon(Icons.star_rounded, size: 16, color: scheme.primary),
            ],
          ],
        ),
        subtitle: Text(
          _hasSubforums
              ? '${forum.subforums.length} 个子版块'
                  '${forum.newThreadCount > 0 ? ' · ${forum.newThreadCount} 新帖' : ''}'
              : '${formatCount(forum.threads)} 主题 · ${formatCount(forum.posts)} 帖子'
                  '${forum.moderators.isNotEmpty ? ' · 版主: ${forum.moderators.join("、")}' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        trailing: Icon(
          _hasSubforums ? Icons.arrow_forward_ios_rounded : Icons.chevron_right_rounded,
          size: _hasSubforums ? 16 : 24,
        ),
        onTap: () => _open(context),
        onLongPress: () => _toggleFavorite(context, ref),
      ),
    );
  }
}
