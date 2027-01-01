import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/site_controller.dart';
import '../widgets/common.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  late final AppRepository _repo;
  List<NotificationItem> _items = const [];
  bool _loading = true;
  bool _updating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _items = AppRepository.cachedNotifications();
    _loading = _items.isEmpty;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _updating = true;
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final items = await _repo.notifications();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _updating = false;
      });
      ref.read(siteProvider.notifier).refreshUnread();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_items.isEmpty) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  Future<void> _markAll() async {
    try {
      await _repo.notifyReadAll();
      await _load();
      if (mounted) showToast(context, '已全部标记为已读');
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // SSE 推送新通知时自动刷新列表，无需手动下拉。
    ref.listen(siteProvider.select((s) => s.notificationVersion), (_, _) => _load());
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('通知中心'),
        actions: [
          TextButton(onPressed: _markAll, child: const Text('全部已读')),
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
                        child: _items.isEmpty
                            ? const EmptyState(icon: Icons.notifications_none_rounded, message: '暂无通知')
                            : ListView.separated(
                                itemCount: _items.length,
                                separatorBuilder: (_, _) => const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final item = _items[i];
                                  return ListTile(
                                    leading: Avatar(
                                        url: item.actorAvatar,
                                        name: item.actorName,
                                        radius: 18),
                                    title: Text(
                                      '${item.actorName.isNotEmpty ? "${item.actorName} " : ''}${item.content}',
                                      style: TextStyle(
                                        fontWeight: item.isRead ? FontWeight.w400 : FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text(formatTime(item.dateline),
                                        style: TextStyle(
                                            fontSize: 11, color: scheme.onSurfaceVariant)),
                                    trailing: item.isRead
                                        ? null
                                        : Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: scheme.primary,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                    onTap: () async {
                                      if (!item.isRead) {
                                        try {
                                          await _repo.notifyRead(item.id);
                                          setState(() => _items[i] = NotificationItem(
                                                id: item.id,
                                                type: item.type,
                                                actorUid: item.actorUid,
                                                actorName: item.actorName,
                                                actorAvatar: item.actorAvatar,
                                                content: item.content,
                                                isRead: true,
                                                dateline: item.dateline,
                                              ));
                                          ref.read(siteProvider.notifier).refreshUnread();
                                        } catch (_) {}
                                      }
                                    },
                                  );
                                },
                              ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
