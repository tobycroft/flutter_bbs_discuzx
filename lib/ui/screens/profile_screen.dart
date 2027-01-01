import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';
import '../../state/update_controller.dart';
import '../widgets/common.dart';
import '../widgets/content_font_size_tile.dart';
import '../widgets/display_mode.dart';
import '../widgets/oled_tile.dart';
import '../widgets/proxy_settings_tile.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late final AppRepository _repo;
  late final TabController _tabs;
  List<ThreadRow> _threads = AppRepository.cachedMyThreads();
  List<ThreadRow> _replies = AppRepository.cachedMyReplies();
  List<ThreadRow> _favorites = AppRepository.cachedMyFavorites();
  List<ThreadRow> _history = AppRepository.cachedHistory();
  bool _loading = false;
  bool _updating = false;
  String _cacheSummary = '';
  bool _clearing = false;

  bool get _hasCachedContent =>
      _threads.isNotEmpty ||
      _replies.isNotEmpty ||
      _favorites.isNotEmpty ||
      _history.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _tabs = TabController(length: 4, vsync: this);
    _refreshCacheStats();
    if (ref.read(authProvider).isLogin) _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refreshCacheStats() async {
    final stats = await Utils.instance.cacheStats();
    if (!mounted) return;
    setState(() =>
        _cacheSummary = '${stats.count} 个文件 · ${Utils.formatBytes(stats.bytes)}');
  }

  Future<void> _load() async {
    setState(() {
      _updating = true;
      _loading = !_hasCachedContent;
    });
    try {
      final results = await Future.wait([
        _repo.myThreads(),
        _repo.myReplies(),
        _repo.myFavorites(),
        _repo.history(),
      ]);
      if (!mounted) return;
      setState(() {
        _threads = results[0];
        _replies = results[1];
        _favorites = results[2];
        _history = results[3];
        _loading = false;
        _updating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _updating = false;
      });
    }
  }

  Future<void> _clearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('清空本地缓存'),
        content: const Text(
          '将清空已缓存的主贴、回复、版块列表与图片，下次打开页面时重新联网加载；'
          '登录状态与显示设置不受影响。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('清空')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _clearing = true);
    await Utils.instance.clearAllCache();
    if (ref.read(authProvider).isLogin) {
      setState(() {
        _threads = const [];
        _replies = const [];
        _favorites = const [];
        _history = const [];
      });
      await _load();
    }
    await _refreshCacheStats();
    if (mounted) {
      setState(() => _clearing = false);
      showToast(context, '本地缓存已清空');
    }
  }

  Widget _cacheClearTile() => ListTile(
        dense: true,
        leading: const Icon(Icons.delete_sweep_outlined),
        title: const Text('清空缓存'),
        subtitle: Text(_cacheSummary.isEmpty ? '帖子、图片与列表数据' : _cacheSummary),
        trailing: _clearing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded),
        onTap: _clearing ? null : _clearCache,
      );

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('仅退出当前手机端登录态，不影响电脑端登录。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('退出')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(authProvider.notifier).logout();
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    ref.listen(authProvider, (previous, next) {
      if (previous?.isLogin == true && !next.isLogin) {
        setState(() {
          _threads = const [];
          _replies = const [];
          _favorites = const [];
          _history = const [];
        });
      }
      if (previous?.isLogin != next.isLogin && next.isLogin) _load();
    });
    if (!auth.isLogin) {
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        appBar: AppBar(title: const Text('我的')),
        body: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: [
                  Icon(Icons.account_circle_outlined,
                      size: 64, color: scheme.outline),
                  const SizedBox(height: 16),
                  Text('未登录',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('登录后查看个人资料、通知与管理入口',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => context
                        .push('/login?redirect=${Uri.encodeComponent('/me')}'),
                    child: const Text('登录'),
                  ),
                ],
              ),
            ),
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  const ContentFontSizeTile(),
                  const OledOptimizedTile(),
                  const ProxySettingsTile(),
                  _cacheClearTile(),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: const Text('系统说明'),
                    subtitle: const Text('存储地址、缓存与权限用途'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/system-info'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final profile = auth.profile;
    final scheme = Theme.of(context).colorScheme;
    ref.watch(siteProvider); // 主题/站点变化时重建页面
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          IconButton(
            tooltip: '退出登录',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Avatar(
                              url: profile?.avatarUrl,
                              name: profile?.username ?? auth.username,
                              radius: 30),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(profile?.username ?? auth.username,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(
                                  '${profile?.groupName ?? ''} · Lv.${profile?.level ?? 1} · ${formatCount(profile?.credits ?? 0)} 积分',
                                  style: TextStyle(
                                      fontSize: 12, color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (profile != null && (profile.isAdmin || profile.canManageReports)) ...[
                        const Divider(height: 20),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (profile.isAdmin)
                              _RoleBadge(
                                label: profile.isSuperAdmin ? '超级管理员' : '管理员',
                                color: scheme.primaryContainer,
                                text: scheme.onPrimaryContainer,
                                icon: Icons.admin_panel_settings_rounded,
                                onTap: () => context.push('/admin'),
                              ),
                            if (profile.canManageReports)
                              _RoleBadge(
                                label: '内容管理',
                                color: scheme.tertiaryContainer,
                                text: scheme.onTertiaryContainer,
                                icon: Icons.gavel_rounded,
                                onTap: () => context.push('/moderation'),
                              ),
                          ],
                        ),
                      ],
                      const Divider(height: 20),
                      Row(
                        children: [
                          const Icon(Icons.contrast_rounded, size: 18),
                          const SizedBox(width: 8),
                          const Text('显示模式'),
                          const Spacer(),
                          const DisplayModeSegment(),
                        ],
                      ),
                      const OledOptimizedTile(contentPadding: EdgeInsets.zero),
                      const ContentFontSizeTile(contentPadding: EdgeInsets.zero),
                      const SizedBox(height: 10),
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.feedback_outlined),
                        title: const Text('站长留言板'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push('/guestbook'),
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final update = ref.watch(updateProvider);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.system_update_alt_outlined),
                            title: const Text('检查更新'),
                            subtitle: update.currentVersion.isEmpty
                                ? null
                                : Text('当前版本 ${update.currentVersion}',
                                    style: const TextStyle(fontSize: 11)),
                            trailing: update.busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.chevron_right_rounded),
                            onTap: update.busy
                                ? null
                                : () async {
                                    await ref
                                        .read(updateProvider.notifier)
                                        .check(manual: true);
                                    if (mounted &&
                                        context.mounted &&
                                        !ref.read(updateProvider).showDialog) {
                                      final err = ref.read(updateProvider).error;
                                      if (err.isEmpty) {
                                        showToast(context, '已是最新版本');
                                      }
                                    }
                                  },
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  const ProxySettingsTile(),
                  _cacheClearTile(),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: const Text('系统说明'),
                    subtitle: const Text('存储地址、缓存与权限用途'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/system-info'),
                  ),
                ],
              ),
            ),
            if (_updating) const DataUpdatingBanner(),
            TabBar(
              controller: _tabs,
              labelStyle: const TextStyle(fontSize: 12),
              tabs: const [
                Tab(text: '主题'),
                Tab(text: '回复'),
                Tab(text: '收藏'),
                Tab(text: '足迹'),
              ],
            ),
            SizedBox(
              height: 460,
              child: _loading
                  ? const LoadingView()
                  : TabBarView(
                      controller: _tabs,
                      children: [
                        _threadList(_threads),
                        _threadList(_replies),
                        _threadList(_favorites),
                        _threadList(_history),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _threadList(List<ThreadRow> list) => list.isEmpty
      ? const EmptyState(message: '暂无记录')
      : ListView.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) => ThreadTile(thread: list[i]),
        );
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({
    required this.label,
    required this.color,
    required this.text,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Color color;
  final Color text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionChip(
        avatar: Icon(icon, size: 16, color: text),
        label: Text(label, style: TextStyle(color: text, fontWeight: FontWeight.w600)),
        backgroundColor: color,
        onPressed: onTap,
      );
}
