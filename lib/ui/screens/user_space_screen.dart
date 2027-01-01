import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../widgets/common.dart';

class UserSpaceScreen extends ConsumerStatefulWidget {
  const UserSpaceScreen({super.key, required this.uid});

  final int uid;

  @override
  ConsumerState<UserSpaceScreen> createState() => _UserSpaceScreenState();
}

class _UserSpaceScreenState extends ConsumerState<UserSpaceScreen> {
  late final AppRepository _repo;
  Map<String, dynamic> _info = {};
  List<ThreadRow> _threads = [];
  bool _loading = true;
  bool _updating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _info = AppRepository.cachedUserInfo(widget.uid) ?? {};
    _threads = AppRepository.cachedUserThreads(widget.uid);
    _loading = _info.isEmpty && _threads.isEmpty;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _updating = true;
      _loading = _info.isEmpty && _threads.isEmpty;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.userInfo(widget.uid),
        _repo.userThreads(widget.uid),
      ]);
      if (!mounted) return;
      setState(() {
        _info = results[0] as Map<String, dynamic>;
        _threads = results[1] as List<ThreadRow>;
        _loading = false;
        _updating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // 有缓存时保留内容，后台刷新失败不整页报错。
        if (_info.isEmpty && _threads.isEmpty) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = asStr(_info['username'], '用户');
    return Scaffold(
      appBar: AppBar(title: Text(name)),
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
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    children: [
                                      Avatar(
                                          url: asStr(_info['avatar_url']),
                                          name: name,
                                          radius: 28),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(name,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium
                                                    ?.copyWith(fontWeight: FontWeight.w700)),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${asStr(_info['group_name'], '会员')} · ${formatCount(asInt(_info['credits']))} 积分',
                                              style: TextStyle(
                                                  fontSize: 12, color: scheme.onSurfaceVariant),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SectionHeader(title: 'TA 的主题'),
                            if (_threads.isEmpty)
                              const EmptyState(message: '暂无主题')
                            else
                              Card(
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: _threads.map((t) => ThreadTile(thread: t)).toList(),
                                ),
                              ),
                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
