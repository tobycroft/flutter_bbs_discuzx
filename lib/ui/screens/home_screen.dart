import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';
import '../widgets/common.dart';

class HomeData {
  final ForumStats stats;
  final List<ForumGroup> groups;
  final List<ThreadRow> hot;
  final List<ThreadRow> latest;

  const HomeData({
    required this.stats,
    required this.groups,
    required this.hot,
    required this.latest,
  });
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppRepository _repo;
  HomeData? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.stats(),
        _repo.tree(),
        _repo.dashboardHot(),
        _repo.dashboardThreads(),
      ]);
      if (!mounted) return;
      setState(() {
        _data = HomeData(
          stats: results[0] as ForumStats,
          groups: results[1] as List<ForumGroup>,
          hot: results[2] as List<ThreadRow>,
          latest: results[3] as List<ThreadRow>,
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final site = ref.watch(siteProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (site.info.siteLogo.startsWith('http'))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: CachedNetworkImagePlaceholder(url: site.info.siteLogo),
                ),
              ),
            Flexible(child: Text(site.info.siteName, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          if (auth.isAdmin)
            IconButton(
              tooltip: '管理后台',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => context.go('/admin'),
            ),
          IconButton(
            tooltip: '切换深浅色',
            icon: Icon(site.themeMode == ThemeMode.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined),
            onPressed: () => ref.read(siteProvider.notifier).setThemeMode(
                  site.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
                ),
          ),
          if (auth.isLogin)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => context.go('/me'),
                child: Avatar(url: auth.avatarUrl, name: auth.username, radius: 16),
              ),
            )
          else
            TextButton(
              onPressed: () => context.go('/login'),
              child: const Text('登录'),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _load();
          await ref.read(siteProvider.notifier).loadSite();
        },
        child: _loading
            ? const LoadingView()
            : _error != null
                ? ErrorView(message: _error!, onRetry: _load)
                : _buildContent(context, _data!, scheme),
      ),
    );
  }

  Widget _buildContent(BuildContext context, HomeData data, ColorScheme scheme) {
    final announcements = data.stats.announcements;
    return ListView(
      children: [
        if (ref.read(siteProvider).info.forumClosed)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('论坛当前已关闭，仅管理员可访问',
                  style: TextStyle(color: scheme.onErrorContainer, fontSize: 13)),
            ),
          ),
        if (announcements.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.campaign_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    asStr(asMap(announcements.first)['title']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: scheme.onPrimaryContainer),
                  ),
                ),
              ],
            ),
          ),
        // 站点统计
        Padding(
          padding: const EdgeInsets.all(12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  _StatCell(label: '主题', value: formatCount(data.stats.threads)),
                  _StatCell(label: '帖子', value: formatCount(data.stats.posts)),
                  _StatCell(label: '会员', value: formatCount(data.stats.members)),
                  _StatCell(label: '在线', value: formatCount(data.stats.onlineTotal)),
                ],
              ),
            ),
          ),
        ),
        SectionHeader(
          title: '版块导航',
          trailing: TextButton(
            onPressed: () => context.go('/forums'),
            child: const Text('全部版块'),
          ),
        ),
        ..._buildGroups(context, data.groups),
        if (data.hot.isNotEmpty) ...[
          const SectionHeader(title: '热门主题'),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: data.hot.take(6).map((t) => ThreadTile(thread: t)).toList(),
            ),
          ),
        ],
        if (data.latest.isNotEmpty) ...[
          const SectionHeader(title: '最新发布'),
          Card(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: data.latest.take(8).map((t) => ThreadTile(thread: t)).toList(),
            ),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  List<Widget> _buildGroups(BuildContext context, List<ForumGroup> groups) {
    final scheme = Theme.of(context).colorScheme;
    return groups.take(3).map((group) {
      final visible = group.forums.take(6).toList();
      if (visible.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                child: Text(group.name,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary)),
              ),
              ...visible.map((forum) => ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        forum.name.isEmpty ? '版' : forum.name.substring(0, 1),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: scheme.onPrimaryContainer),
                      ),
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(forum.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        if (forum.newThreadCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: scheme.error,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text('${forum.newThreadCount}',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 10)),
                          ),
                      ],
                    ),
                    subtitle: Text(
                      '${formatCount(forum.threads)} 主题 · ${formatCount(forum.todayPosts)} 今日',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                    onTap: () => context.push('/forum/${forum.fid}'),
                  )),
            ],
          ),
        ),
      );
    }).toList();
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      );
}

/// 站点 Logo 的轻量缓存组件（避免首页引入额外依赖）。
class CachedNetworkImagePlaceholder extends StatelessWidget {
  const CachedNetworkImagePlaceholder({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => Image.network(
        url,
        width: 28,
        height: 28,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
}
