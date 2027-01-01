import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../widgets/common.dart';

class ThreadScreen extends ConsumerStatefulWidget {
  const ThreadScreen({super.key, required this.tid, this.authorOnly = false});

  final int tid;
  final bool authorOnly;

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends ConsumerState<ThreadScreen> {
  late final AppRepository _repo;
  ThreadDetail? _detail;
  Map<String, dynamic> _permission = {};
  Map<int, UserCard> _cards = {};
  int _page = 1;
  bool _authorOnly = false;
  bool _loading = true;
  bool _updating = false;
  String? _error;
  final _replyController = TextEditingController();
  bool _sending = false;
  bool _liked = false;
  bool _favorited = false;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _authorOnly = widget.authorOnly;
    // 首帧直接展示上次浏览时缓存的主贴与各楼层，随后后台静默拉取最新数据。
    _detail = AppRepository.cachedThreadDetail(
      widget.tid,
      page: _page,
      authorOnly: _authorOnly,
    );
    _permission = AppRepository.cachedThreadPermission(widget.tid);
    _liked = AppRepository.cachedLikeStatus(widget.tid);
    _cards = AppRepository.cachedUserCards(_uidsOf(_detail));
    _loading = _detail == null;
    _load();
  }

  @override
  void dispose() {
    _replyController.dispose();
    super.dispose();
  }

  List<int> _uidsOf(ThreadDetail? detail) {
    if (detail == null) return const [];
    return detail.posts.map((p) => p.authorUid).toList()
      ..add(detail.info.authorUid);
  }

  /// 切换到另一页 / 只看楼主时先同步读该组合的缓存，避免闪出整页加载态。
  void _showCachedPage() {
    _detail = AppRepository.cachedThreadDetail(
      widget.tid,
      page: _page,
      authorOnly: _authorOnly,
    );
    _cards = AppRepository.cachedUserCards(_uidsOf(_detail));
    _loading = _detail == null;
  }

  Future<T> _silent<T>(Future<T> Function() run, T fallback) async {
    try {
      return await run();
    } catch (_) {
      return fallback;
    }
  }

  Future<void> _load() async {
    setState(() {
      _updating = true;
      _loading = _detail == null;
      _error = null;
    });
    try {
      final detail = await _repo.threadDetail(
        widget.tid,
        page: _page,
        authorOnly: _authorOnly,
      );
      if (!mounted) return;
      // 主贴与楼层先替换，卡片/权限/点赞随后补齐；断网时仓库自动回退本地缓存。
      setState(() {
        _detail = detail;
        _loading = false;
        // 主贴与楼层已更新，权限/用户卡片/点赞状态继续静默补齐，不再占用更新提示条。
        _updating = false;
      });
      final uids = detail.posts.map((p) => p.authorUid).toList()
        ..add(detail.info.authorUid);
      final results = await Future.wait<dynamic>([
        _silent(() => _repo.threadPermission(widget.tid), <String, dynamic>{}),
        _silent(() => _repo.userCards(uids), <int, UserCard>{}),
        _silent<bool>(() async {
          if (!ref.read(authProvider).isLogin) return false;
          return await _repo.likeStatus(widget.tid);
        }, false),
      ]);
      if (!mounted) return;
      setState(() {
        _permission = results[0] as Map<String, dynamic>;
        _cards = results[1] as Map<int, UserCard>;
        _liked = results[2];
        _updating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // 已有离线缓存时不显示整页错误，保留上次内容继续浏览。
        if (_detail == null) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  Future<void> _toggleLike() async {
    if (!ref.read(authProvider).isLogin) {
      context.push('/login?redirect=/thread/${widget.tid}');
      return;
    }
    try {
      if (_liked) {
        await _repo.unlike('1', widget.tid);
      } else {
        await _repo.like('1', widget.tid);
      }
      setState(() => _liked = !_liked);
      if (mounted) showToast(context, _liked ? '已点赞' : '已取消点赞');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _toggleFavorite() async {
    if (!ref.read(authProvider).isLogin) {
      context.push('/login?redirect=/thread/${widget.tid}');
      return;
    }
    try {
      if (_favorited) {
        await _repo.unfavorite('1', widget.tid);
      } else {
        await _repo.favorite('1', widget.tid);
      }
      setState(() => _favorited = !_favorited);
      if (mounted) showToast(context, _favorited ? '已收藏' : '已取消收藏');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _report() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('举报主题'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '请填写举报原因'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('提交')),
        ],
      ),
    );
    if (reason == null || reason.isEmpty) return;
    try {
      await _repo.report(widget.tid, reason: reason);
      if (mounted) showToast(context, '举报已提交');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  Future<void> _sendReply() async {
    final content = _replyController.text.trim();
    if (content.isEmpty) return;
    setState(() => _sending = true);
    try {
      await _repo.replyThread(widget.tid, content);
      _replyController.clear();
      _page = _detail?.pageCount ?? 1;
      await _load();
      if (mounted) showToast(context, '回复成功');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _moderatorMenu() {
    final canModerate = asBool(_permission['can_moderate']) ||
        ref.read(authProvider).isAdmin;
    if (!canModerate) return;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.push_pin_outlined),
              title: const Text('置顶 / 取消置顶'),
              onTap: () async {
                final level = (_detail?.info.displayorder ?? 0) > 0 ? 0 : 1;
                Navigator.pop(ctx);
                try {
                  await _repo.setDisplayOrder(widget.tid, level);
                  await _load();
                } catch (e) {
                  if (mounted) showToast(context, '$e', error: true);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('加精 / 取消加精'),
              onTap: () async {
                final level = (_detail?.info.digest ?? 0) > 0 ? 0 : 1;
                Navigator.pop(ctx);
                try {
                  await _repo.setDigest(widget.tid, level);
                  await _load();
                } catch (e) {
                  if (mounted) showToast(context, '$e', error: true);
                }
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
              title: Text('删除主题',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('确认删除'),
                    content: const Text('删除后不可恢复，确定继续？'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('删除')),
                    ],
                  ),
                );
                if (ok != true) return;
                try {
                  await _repo.deleteThread(widget.tid);
                  if (mounted) {
                    showToast(context, '主题已删除');
                    context.pop();
                  }
                } catch (e) {
                  if (mounted) showToast(context, '$e', error: true);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final detail = _detail;
    final canReply = detail?.canPost != false && auth.isLogin;
    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.info.title ?? '主题', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '只看楼主',
            icon: Icon(_authorOnly
                ? Icons.person_pin_rounded
                : Icons.person_pin_circle_outlined),
            onPressed: () {
              setState(() {
                _authorOnly = !_authorOnly;
                _page = 1;
                _showCachedPage();
              });
              _load();
            },
          ),
          if (auth.isAdmin || asBool(_permission['can_moderate']))
            IconButton(
              tooltip: '管理操作',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: _moderatorMenu,
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : Column(
                  children: [
                    if (_updating) const DataUpdatingBanner(),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          children: [
                            _threadHeader(detail!, context),
                            const Divider(height: 1),
                            if (detail.onlyAuthor && !detail.onlyAuthorVisible)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.tertiaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text('此帖仅作者可见，仅显示你自己的楼层'),
                                ),
                              ),
                            ...detail.posts.map((p) => _postCard(p, context)),
                            if (detail.attachments.isNotEmpty)
                              _attachmentsCard(detail.attachments, context),
                            _pagination(detail, context),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
      bottomNavigationBar: canReply
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _replyController,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: '写一条回复…',
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _sending ? null : _sendReply,
                      child: Text(_sending ? '发送中' : '回复'),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _threadHeader(ThreadDetail detail, BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final info = detail.info;
    final card = _cards[info.authorUid];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (info.typeName.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(info.typeName,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onPrimaryContainer)),
                ),
              const SizedBox(width: 8),
              Text('浏览 ${formatCount(info.views)} · 回复 ${formatCount(info.replies)}',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          Text(info.title,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            children: [
              Avatar(
                  url: card?.avatarUrl,
                  name: info.author,
                  radius: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: info.authorUid > 0
                          ? () => context.push('/space/${info.authorUid}')
                          : null,
                      child: Text(info.author,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    Text(formatTime(info.dateline, full: true),
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              IconButton(
                  onPressed: _toggleLike,
                  icon: Icon(_liked ? Icons.thumb_up_rounded : Icons.thumb_up_alt_outlined,
                      color: _liked ? scheme.primary : null),
                  tooltip: '点赞'),
              IconButton(
                  onPressed: _toggleFavorite,
                  icon: Icon(_favorited ? Icons.star_rounded : Icons.star_border_rounded,
                      color: _favorited ? scheme.tertiary : null),
                  tooltip: '收藏'),
              IconButton(
                  onPressed: _report,
                  icon: const Icon(Icons.flag_outlined),
                  tooltip: '举报'),
            ],
          ),
          if (info.contentHtml.isNotEmpty) ...[
            const Divider(height: 16),
            RichHtml(
              html: info.contentHtml,
              onImageTap: (url) => launchUrl(Uri.parse(url),
                  mode: LaunchMode.externalApplication),
            ),
          ],
        ],
      ),
    );
  }

  Widget _postCard(Post post, BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = _cards[post.authorUid];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Avatar(url: card?.avatarUrl, name: post.authorName, radius: 15),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(post.authorName,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        if (card != null && card.groupName.isNotEmpty)
                          Text('${card.groupName} · ${formatCount(card.credits)} 积分',
                              style: TextStyle(
                                  fontSize: 11, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  Text('#${post.position}',
                      style: TextStyle(fontSize: 12, color: scheme.outline)),
                ],
              ),
              if (post.subject.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(post.subject,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              ],
              const SizedBox(height: 8),
              if (post.hidden)
                Text('该楼层内容不可见',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13))
              else
                RichHtml(
                  html: post.contentHtml,
                  onImageTap: (url) => launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication),
                ),
              const SizedBox(height: 6),
              Text(formatTime(post.dateline, full: true),
                  style: TextStyle(fontSize: 11, color: scheme.outline)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentsCard(List<Attachment> attachments, BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('附件 (${attachments.length})',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              ...attachments.map((a) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.attach_file_rounded),
                    title: Text(a.name.isEmpty ? '附件' : a.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      if (a.url.startsWith('http')) {
                        launchUrl(Uri.parse(a.url),
                            mode: LaunchMode.externalApplication);
                      }
                    },
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pagination(ThreadDetail detail, BuildContext context) {
    if (detail.pageCount <= 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton.icon(
            onPressed: _page > 1
                ? () {
                    setState(() {
                      _page--;
                      _showCachedPage();
                    });
                    _load();
                  }
                : null,
            icon: const Icon(Icons.chevron_left_rounded),
            label: const Text('上一页'),
          ),
          Text('$_page / ${detail.pageCount}',
              style: Theme.of(context).textTheme.bodyMedium),
          OutlinedButton.icon(
            onPressed: _page < detail.pageCount
                ? () {
                    setState(() {
                      _page++;
                      _showCachedPage();
                    });
                    _load();
                  }
                : null,
            label: const Text('下一页'),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}
