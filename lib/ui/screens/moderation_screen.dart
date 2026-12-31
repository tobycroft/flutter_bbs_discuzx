import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/repositories.dart';
import '../widgets/common.dart';

class ModerationScreen extends ConsumerStatefulWidget {
  const ModerationScreen({super.key});

  @override
  ConsumerState<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends ConsumerState<ModerationScreen>
    with SingleTickerProviderStateMixin {
  late final AppRepository _repo;
  late final TabController _tabs;
  List<dynamic> _reports = [];
  List<dynamic> _threads = [];
  List<dynamic> _forumAudit = [];
  int _auditStatus = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.reports(),
        _repo.moderationThreads(status: _auditStatus),
        _repo.forumAudit(),
      ]);
      if (!mounted) return;
      setState(() {
        _reports = results[0];
        _threads = results[1];
        _forumAudit = results[2];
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

  Future<void> _handleReport(int id, int status) async {
    try {
      await _repo.handleReport(id, status);
      if (mounted) showToast(context, status == 1 ? '已确认处理' : '已忽略');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _audit(int tid, int status) async {
    try {
      await _repo.auditThread(tid, status);
      if (mounted) showToast(context, '审核状态已保存');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _setReadLevel(int tid) async {
    final controller = TextEditingController(text: '1');
    final raw = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('设置阅读等级 (0~6)'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '等级'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('保存')),
        ],
      ),
    );
    final level = int.tryParse(raw ?? '');
    if (level == null || level < 0 || level > 6) return;
    try {
      await _repo.setThreadReadLevel(tid, level);
      if (mounted) showToast(context, '阅读等级已保存');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _toggleForumAudit(int fid, bool current) async {
    try {
      await _repo.updateForumAudit(fid, !current);
      if (mounted) showToast(context, '已更新版块审核设置');
      await _load();
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('内容管理'),
          bottom: TabBar(
            controller: _tabs,
            tabs: [
              Tab(text: '举报 (${_reports.length})'),
              Tab(text: '主题审核'),
              Tab(text: '版块审核'),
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
                      RefreshIndicator(onRefresh: _load, child: _reportList()),
                      RefreshIndicator(onRefresh: _load, child: _threadList()),
                      RefreshIndicator(onRefresh: _load, child: _forumList()),
                    ],
                  ),
      );

  Widget _reportList() {
    if (_reports.isEmpty) return const EmptyState(message: '暂无举报');
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      itemCount: _reports.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final r = asMap(_reports[i]);
        final status = asInt(r['status']);
        return ListTile(
          title: Text(asStr(r['title'], '主题 #${r['tid']}'),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Text('举报人：${asStr(r['reporter_name'], "匿名")} · ${asStr(r['forum_name'])}'),
              Text('原因：${asStr(r['reason'])}',
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(formatTime(r['dateline']),
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              if (status != 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(status == 1 ? '已确认处理' : '已忽略',
                      style: TextStyle(fontSize: 11, color: scheme.primary)),
                ),
            ],
          ),
          isThreeLine: true,
          onTap: () => context.push('/thread/${asInt(r['tid'])}'),
          trailing: status == 0
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '确认处理',
                      icon: Icon(Icons.check_circle_outline, color: scheme.primary),
                      onPressed: () => _handleReport(asInt(r['id']), 1),
                    ),
                    IconButton(
                      tooltip: '忽略',
                      icon: const Icon(Icons.cancel_outlined),
                      onPressed: () => _handleReport(asInt(r['id']), 2),
                    ),
                  ],
                )
              : null,
        );
      },
    );
  }

  Widget _threadList() => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Text('状态：'),
                ...[
                  (-1, '全部'),
                  (0, '待审'),
                  (1, '通过'),
                  (2, '拒绝'),
                ].map((e) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(e.$2),
                        selected: _auditStatus == e.$1,
                        onSelected: (_) {
                          setState(() => _auditStatus = e.$1);
                          _load();
                        },
                      ),
                    )),
              ],
            ),
          ),
          Expanded(
            child: _threads.isEmpty
                ? const EmptyState(message: '暂无主题')
                : ListView.separated(
                    itemCount: _threads.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = asMap(_threads[i]);
                      final tid = asInt(r['tid']);
                      final status = asInt(r['audit_status']);
                      return ListTile(
                        title: Text(asStr(r['title']),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${asStr(r['author_name'] ?? r['author'])} · ${asStr(r['forum_name'])} · ${formatTime(r['dateline'])}'),
                        onTap: () => context.push('/thread/$tid'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (status != 1)
                              IconButton(
                                  tooltip: '通过',
                                  icon: const Icon(Icons.check_circle_outline),
                                  onPressed: () => _audit(tid, 1)),
                            if (status != 2)
                              IconButton(
                                  tooltip: '拒绝',
                                  icon: const Icon(Icons.block_outlined),
                                  onPressed: () => _audit(tid, 2)),
                            IconButton(
                                tooltip: '阅读等级',
                                icon: const Icon(Icons.lock_outline),
                                onPressed: () => _setReadLevel(tid)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      );

  Widget _forumList() {
    if (_forumAudit.isEmpty) return const EmptyState(message: '暂无版块');
    return ListView.separated(
      itemCount: _forumAudit.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final r = asMap(_forumAudit[i]);
        final fid = asInt(r['fid']);
        final enabled = asBool(r['audit_new_threads']);
        return SwitchListTile(
          title: Text(asStr(r['name'] ?? r['forum_name'], '版块 $fid')),
          subtitle: const Text('新发主题需要审核'),
          value: enabled,
          onChanged: (v) => _toggleForumAudit(fid, enabled),
        );
      },
    );
  }
}
