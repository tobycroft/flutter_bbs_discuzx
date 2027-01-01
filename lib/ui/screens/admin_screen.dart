import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';
import '../widgets/common.dart';

class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends ConsumerState<AdminScreen>
    with SingleTickerProviderStateMixin {
  late final AppRepository _repo;
  late final TabController _tabs;
  Map<String, dynamic> _status = {};
  Map<String, dynamic> _seo = {};
  List<dynamic> _users = [];
  List<dynamic> _records = [];
  List<dynamic> _guestbook = [];
  List<dynamic> _dashboardSettings = [];
  final _userKeyword = TextEditingController();
  final _siteName = TextEditingController();
  final _siteDesc = TextEditingController();
  final _siteFooter = TextEditingController();
  final _seoKeywords = TextEditingController();
  final _seoSupplement = TextEditingController();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _tabs = TabController(length: 4, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _userKeyword.dispose();
    _siteName.dispose();
    _siteDesc.dispose();
    _siteFooter.dispose();
    _seoKeywords.dispose();
    _seoSupplement.dispose();
    super.dispose();
  }

  Future<void> _load({bool users = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final isSuper = ref.read(authProvider).isSuperAdmin;
      final results = await Future.wait([
        _repo.forumStatus(),
        _repo.siteSettings(),
        _repo.seoSettings(),
        _repo.loginRecords(limit: 30),
        _repo.dashboardSettings(),
        if (users) _repo.adminUsers(keyword: _userKeyword.text.trim()),
        if (isSuper) _repo.guestbookMessages(limit: 30),
      ]);
      if (!mounted) return;
      int idx = 0;
      final status = asMap(results[idx++]);
      final site = asMap(results[idx++]);
      final seo = asMap(results[idx++]);
      final records = asList(asMap(results[idx++])['list']);
      final dash = asList(asMap(results[idx++])['list']);
      final userList = users ? asList(asMap(results[idx++])['list']) : _users;
      final guestbook = isSuper ? asList(asMap(results[idx++])['list']) : _guestbook;
      setState(() {
        _status = status;
        _seo = seo;
        _records = records;
        _dashboardSettings = dash;
        _users = userList;
        _guestbook = guestbook;
        _siteName.text = asStr(site['site_name']);
        _siteDesc.text = asStr(site['site_description']);
        _siteFooter.text = asStr(site['site_footer']);
        _seoKeywords.text = asStr(seo['site_keywords']);
        _seoSupplement.text = asStr(seo['seo_description_supplement']);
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

  Future<void> _saveStatus(Map<String, dynamic> payload) async {
    try {
      await _repo.updateForumStatus(payload);
      if (mounted) showToast(context, '论坛状态已更新');
      await _load(users: false);
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _saveSite() async {
    try {
      await _repo.updateSiteSettings({
        'site_name': _siteName.text.trim(),
        'site_description': _siteDesc.text.trim(),
        'site_footer': _siteFooter.text.trim(),
      });
      await ref.read(siteProvider.notifier).loadSite();
      if (mounted) showToast(context, '站点信息已保存');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _saveSeo() async {
    try {
      await _repo.updateSeoSettings({
        'site_keywords': _seoKeywords.text.trim(),
        'seo_description_supplement': _seoSupplement.text.trim(),
      });
      if (mounted) showToast(context, 'SEO 设置已保存');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _runAction(Future<void> Function() action, String label) async {
    try {
      await action();
      if (mounted) showToast(context, '$label 完成');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _adjustCredits(int uid) async {
    final deltaCtrl = TextEditingController();
    final remarkCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('调整用户 $uid 积分'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: deltaCtrl,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(labelText: '积分增减（可负数）'),
            ),
            const SizedBox(height: 10),
            TextField(controller: remarkCtrl, decoration: const InputDecoration(labelText: '备注')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('保存')),
        ],
      ),
    );
    final delta = int.tryParse(deltaCtrl.text.trim());
    if (ok != true || delta == null || delta == 0) return;
    try {
      await _repo.adjustCredits(uid, delta, remarkCtrl.text.trim());
      if (mounted) showToast(context, '积分已调整');
      await _load(users: false);
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _assignRole(int uid) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('为用户 $uid 分配角色'),
        children: [
          for (final role in ['admin', 'super_moderator', 'moderator'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, role),
              child: Text(role),
            ),
        ],
      ),
    );
    if (picked == null) return;
    try {
      await _repo.assignRole(uid, picked);
      if (mounted) showToast(context, '角色已分配');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    if (!auth.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('管理后台')),
        body: const Center(child: Text('需要管理员权限')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('管理后台'),
        actions: [
          if (auth.canModerate)
            IconButton(
              tooltip: '内容管理',
              icon: const Icon(Icons.gavel_outlined),
              onPressed: () => context.push('/moderation'),
            ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: '概览'),
            Tab(text: '站点'),
            Tab(text: '用户'),
            Tab(text: '系统'),
          ],
        ),
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : TabBarView(
                  controller: _tabs,
                  children: [
                    RefreshIndicator(onRefresh: _load, child: _overview(auth.isSuperAdmin)),
                    RefreshIndicator(onRefresh: _load, child: _sitePanel(auth.isSuperAdmin)),
                    RefreshIndicator(onRefresh: _load, child: _usersPanel()),
                    RefreshIndicator(onRefresh: _load, child: _systemPanel()),
                  ],
                ),
    );
  }

  Widget _overview(bool isSuper) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('论坛开关',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('关闭论坛（仅管理员可访问）'),
                    value: asBool(_status['closed']),
                    onChanged: isSuper
                        ? (v) => _saveStatus({
                              'closed': v,
                              'registration_enabled': asBool(_status['registration_enabled']),
                              'login_enabled': asBool(_status['login_enabled']),
                            })
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('允许注册'),
                    value: asBool(_status['registration_enabled']),
                    onChanged: isSuper
                        ? (v) => _saveStatus({
                              'closed': asBool(_status['closed']),
                              'registration_enabled': v,
                              'login_enabled': asBool(_status['login_enabled']),
                            })
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('允许普通用户登录'),
                    value: asBool(_status['login_enabled']),
                    onChanged: isSuper
                        ? (v) => _saveStatus({
                              'closed': asBool(_status['closed']),
                              'registration_enabled': asBool(_status['registration_enabled']),
                              'login_enabled': v,
                            })
                        : null,
                  ),
                  if (!isSuper)
                    Text('仅超级管理员可修改论坛开关',
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('运维操作',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _runAction(_repo.dashboardRefreshNow, '看板刷新'),
                        icon: const Icon(Icons.dashboard_customize_outlined),
                        label: const Text('刷新看板'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _runAction(_repo.sitemapRefresh, 'Sitemap 更新'),
                        icon: const Icon(Icons.account_tree_outlined),
                        label: const Text('更新 Sitemap'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _runAction(_repo.clearUserCache, '用户缓存清理'),
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: const Text('清理用户缓存'),
                      ),
                      if (isSuper)
                        OutlinedButton.icon(
                          onPressed: () => _runAction(_repo.guestbookMarkRead, '留言已读'),
                          icon: const Icon(Icons.mark_email_read_outlined),
                          label: const Text('留言全部已读'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (isSuper && _guestbook.isNotEmpty) ...[
            const SectionHeader(title: '站长留言'),
            Card(
              child: Column(
                children: _guestbook.take(10).map((m) {
                  final row = asMap(m);
                  return ListTile(
                    dense: true,
                    title: Text(asStr(row['content']), maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                        '${asStr(row['contact'])} · ${formatTime(row['dateline'])}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: () async {
                        try {
                          await _repo.guestbookDelete([asInt(row['id'])]);
                          await _load(users: false);
                        } catch (e) {
                          if (mounted) showToast(context, '$e', error: true);
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
          const SectionHeader(title: '最近登录记录'),
          Card(
            child: _records.isEmpty
                ? const EmptyState(message: '暂无记录')
                : Column(
                    children: _records.take(15).map((r) {
                      final row = asMap(r);
                      return ListTile(
                        dense: true,
                        title: Text(asStr(row['username']),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                            '${asStr(row['ip'])} · ${formatTime(row['dateline'])}'),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 20),
        ],
      );

  Widget _sitePanel(bool isSuper) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('站点信息',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _siteName,
                    decoration: const InputDecoration(labelText: '站点名称'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _siteDesc,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: '站点描述（SEO）', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _siteFooter,
                    maxLines: 4,
                    decoration: const InputDecoration(
                        labelText: '页脚内容', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                      onPressed: _saveSite, child: const Text('保存站点信息')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SEO 设置',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _seoKeywords,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: '站点关键词'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _seoSupplement,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: '描述补充文案', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _saveSeo, child: const Text('保存 SEO 设置')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      );

  Widget _usersPanel() => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _userKeyword,
                    decoration: const InputDecoration(
                      hintText: '搜索用户名或邮箱',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onSubmitted: (_) => _load(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _load, child: const Text('搜索')),
              ],
            ),
          ),
          Expanded(
            child: _users.isEmpty
                ? const EmptyState(message: '没有用户')
                : ListView.separated(
                    itemCount: _users.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final u = asMap(_users[i]);
                      final uid = asInt(u['uid']);
                      final scheme = Theme.of(context).colorScheme;
                      return ListTile(
                        dense: true,
                        title: Text(asStr(u['username']),
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                            'UID $uid · ${asStr(u['group_name'])} · ${formatCount(asInt(u['credits']))} 积分 · Lv.${asInt(u['level'], 1)}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                                tooltip: '调整积分',
                                icon: Icon(Icons.tune_rounded, color: scheme.primary),
                                onPressed: () => _adjustCredits(uid)),
                            IconButton(
                                tooltip: '分配角色',
                                icon: const Icon(Icons.badge_outlined),
                                onPressed: () => _assignRole(uid)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      );

  Widget _systemPanel() => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('看板显示设置',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (_dashboardSettings.isEmpty)
                    Text('暂无可配置项',
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant))
                  else
                    ..._dashboardSettings.map((item) {
                      final m = asMap(item);
                      return ListTile(
                        dense: true,
                        title: Text(asStr(m['name'] ?? m['title'] ?? m['key'])),
                        subtitle: Text(asStr(m['value'] ?? '')),
                        trailing: Switch(
                          value: asBool(m['enabled'] ?? m['value']),
                          onChanged: (v) async {
                            final key = asStr(m['key']);
                            if (key.isEmpty) return;
                            try {
                              await _repo.updateDashboardSettings({key: v});
                              if (mounted) showToast(context, '已保存');
                              await _load(users: false);
                            } catch (e) {
                              if (mounted) showToast(context, '$e', error: true);
                            }
                          },
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: const Text('Sitemap 状态'),
              subtitle: Text('上次更新：${asStr(_seo['site_url'], '未设置规范地址')}'),
              trailing: FilledButton.tonal(
                  onPressed: () => _runAction(_repo.sitemapRefresh, 'Sitemap 更新'),
                  child: const Text('立即更新')),
            ),
          ),
          const SizedBox(height: 20),
        ],
      );
}
