import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api_error.dart';
import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../widgets/common.dart';

class ForumScreen extends ConsumerStatefulWidget {
  const ForumScreen({super.key, required this.fid});

  final int fid;

  @override
  ConsumerState<ForumScreen> createState() => _ForumScreenState();
}

class _ForumScreenState extends ConsumerState<ForumScreen> {
  late final AppRepository _repo;
  Forum? _forum;
  List<ThreadRow> _threads = [];
  String _order = 'lastpost';
  int _typeid = 0;
  int _digest = 0;
  String _cursor = '';
  int _beforeTid = 0;
  bool _hasMore = false;
  bool _loading = true;
  bool _updating = true;
  bool _loadingMore = false;
  String? _error;
  ApiException? _accessDenied;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _forum = AppRepository.cachedForum(widget.fid);
    _seedCachedPage();
    _loading = _threads.isEmpty;
    _load(refresh: true);
  }

  /// 按当前排序/分类/精华组合读取缓存，切换筛选条件时也能先显示历史结果。
  void _seedCachedPage() {
    final cachedPage = AppRepository.cachedForumThreads(
      widget.fid,
      order: _order,
      typeid: _typeid,
      digest: _digest,
    );
    _threads = cachedPage?.list ?? const [];
    _hasMore = cachedPage?.hasMore ?? false;
    if (cachedPage != null && cachedPage.list.isNotEmpty) {
      final last = cachedPage.list.last;
      _beforeTid = last.tid;
      _cursor = '${last.lastpost ?? last.dateline}';
    } else {
      _beforeTid = 0;
      _cursor = '';
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh) {
      setState(() {
        _updating = true;
        _loading = _threads.isEmpty;
        _error = null;
        _accessDenied = null;
        _cursor = '';
        _beforeTid = 0;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final detail = _forum == null ? await _repo.forumDetail(widget.fid) : _forum!;
      final page = await _repo.forumThreads(
        widget.fid,
        order: _order,
        cursor: _cursor,
        beforeTid: _beforeTid,
        typeid: _typeid,
        digest: _digest,
      );
      if (!mounted) return;
      setState(() {
        _forum = detail;
        if (refresh) {
          _threads = page.list;
        } else {
          _threads = [..._threads, ...page.list];
        }
        _hasMore = page.hasMore;
        if (page.list.isNotEmpty) {
          final last = page.list.last;
          _beforeTid = last.tid;
          _cursor = switch (_order) {
            'views' => '${last.views}',
            'replies' => '${last.replies}',
            'dateline' => '${last.dateline}',
            _ => '${last.lastpost ?? last.dateline}',
          };
        }
        _loading = false;
        _updating = false;
        _loadingMore = false;
        _accessDenied = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.isForumAccessDenied) {
          // 未登录优先按「需要登录」处理，已登录才按 User Level 提示门槛。
          _accessDenied = e;
          _error = null;
        } else if (_threads.isEmpty) {
          _error = e.message;
        }
        _loading = false;
        _updating = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // 有缓存主题时保留列表，仅在没有可展示数据时显示整页错误。
        if (_threads.isEmpty) _error = '$e';
        _loading = false;
        _updating = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _markRead() async {
    try {
      await _repo.markForumRead(widget.fid);
      if (mounted) showToast(context, '已标记为已读');
      await _load(refresh: true);
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.isLogin != next.isLogin) {
        _load(refresh: true);
      }
    });
    final scheme = Theme.of(context).colorScheme;
    final forum = _forum;
    final denied = _accessDenied == null
        ? null
        : forumAccessDeniedOf(isLogin: auth.isLogin, error: _accessDenied!);
    return Scaffold(
      appBar: AppBar(
        title: Text(forum?.name ?? '版块', overflow: TextOverflow.ellipsis),
        actions: [
          if (auth.isLogin)
            IconButton(
              tooltip: '标记已读',
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _markRead,
            ),
          PopupMenuButton<String>(
            initialValue: _order,
            onSelected: (v) {
              setState(() {
                _order = v;
                _seedCachedPage();
              });
              _load(refresh: true);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'lastpost', child: Text('按最后回复')),
              PopupMenuItem(value: 'dateline', child: Text('按发布时间')),
              PopupMenuItem(value: 'replies', child: Text('按回复数')),
              PopupMenuItem(value: 'views', child: Text('按浏览量')),
            ],
            icon: const Icon(Icons.sort_rounded),
          ),
        ],
      ),
      floatingActionButton: forum != null &&
              forum.canPost &&
              auth.isLogin
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/post?fid=${forum.fid}'),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('发帖'),
            )
          : null,
      body: Column(
        children: [
          if (_updating) const DataUpdatingBanner(),
          Expanded(
            child: _loading
                ? const LoadingView()
                : denied != null
                    ? AccessDeniedView(
                        message: denied.message,
                        needLogin: denied.needLogin,
                        onLogin: () => context.push(
                            '/login?redirect=${Uri.encodeComponent('/forum/${widget.fid}')}'),
                        onRetry: () => _load(refresh: true),
                        onBack: () => context.pop(),
                      )
                    : _error != null
                        ? ErrorView(message: _error!, onRetry: () => _load(refresh: true))
                        : RefreshIndicator(
                        onRefresh: () => _load(refresh: true),
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            if (n.metrics.pixels >= n.metrics.maxScrollExtent - 120 &&
                                _hasMore &&
                                !_loadingMore) {
                              _load();
                            }
                            return false;
                          },
                          child: ListView(
                            children: [
                              if (forum != null) _forumHeader(forum, scheme),
                              if (forum != null && forum.types.isNotEmpty)
                                SizedBox(
                                  height: 44,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    children: [
                                      _FilterChip(
                                        label: '全部',
                                        selected: _typeid == 0 && _digest == 0,
                                        onTap: () {
                                          setState(() {
                                            _typeid = 0;
                                            _digest = 0;
                                            _seedCachedPage();
                                          });
                                          _load(refresh: true);
                                        },
                                      ),
                                      ...forum.types.map((t) => _FilterChip(
                                            label: t.name,
                                            selected: _typeid == t.id,
                                            onTap: () {
                                              setState(() {
                                                _typeid = t.id;
                                                _digest = 0;
                                                _seedCachedPage();
                                              });
                                              _load(refresh: true);
                                            },
                                          )),
                                      _FilterChip(
                                        label: '精华',
                                        selected: _digest == 1,
                                        onTap: () {
                                          setState(() {
                                            _typeid = 0;
                                            _digest = _digest == 1 ? 0 : 1;
                                            _seedCachedPage();
                                          });
                                          _load(refresh: true);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              if (forum != null && forum.subforums.isNotEmpty)
                                SizedBox(
                                  height: 46,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    children: forum.subforums
                                        .where((sub) => sub.canAccess)
                                        .map((sub) => Padding(
                                              padding: const EdgeInsets.only(right: 8),
                                              child: ActionChip(
                                                label: Text(sub.name),
                                                onPressed: () =>
                                                    context.push('/forum/${sub.fid}'),
                                              ),
                                            ))
                                        .toList(),
                                  ),
                                ),
                              if (_threads.isEmpty)
                                const EmptyState(message: '该版块暂无主题')
                              else
                                ..._threads.map((t) => ThreadTile(thread: t)),
                              if (_loadingMore)
                                const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                )
                              else if (!_hasMore && _threads.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Center(
                                    child: Text('没有更多了',
                                        style: TextStyle(
                                            fontSize: 12, color: scheme.onSurfaceVariant)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _forumHeader(Forum forum, ColorScheme scheme) => Padding(
        padding: const EdgeInsets.all(14),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(forum.name,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (forum.desc.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(forum.desc,
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                ],
                if (forum.rules.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('版规：${forum.rules}',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('${formatCount(forum.threads)} 主题',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 14),
                    Text('${formatCount(forum.posts)} 帖子',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 14),
                    Text('今日 ${formatCount(forum.todayPosts)}',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          visualDensity: VisualDensity.compact,
        ),
      );
}
