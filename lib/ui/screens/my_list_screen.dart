import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../widgets/common.dart';

/// 「我的」下的分类列表：收藏的帖子、我的点赞、浏览足迹、我的主题、我的回复。
/// 统一采用缓存优先加载，断网时仍可查看上次结果。
class MyListScreen extends ConsumerStatefulWidget {
  const MyListScreen({super.key, required this.kind});

  final String kind;

  static const Map<String, String> titles = {
    'favorites': '收藏的帖子',
    'likes': '我的点赞',
    'history': '浏览足迹',
    'threads': '我的主题',
    'replies': '我的回复',
  };

  @override
  ConsumerState<MyListScreen> createState() => _MyListScreenState();
}

class _MyListScreenState extends ConsumerState<MyListScreen> {
  late final AppRepository _repo;
  List<ThreadRow> _items = const [];
  bool _loading = true;
  bool _updating = false;
  String? _error;

  String get _title => MyListScreen.titles[widget.kind] ?? '我的记录';

  List<ThreadRow> _cached() {
    switch (widget.kind) {
      case 'favorites':
        return AppRepository.cachedMyFavorites();
      case 'likes':
        return AppRepository.cachedMyLikes();
      case 'history':
        return AppRepository.cachedHistory();
      case 'threads':
        return AppRepository.cachedMyThreads();
      case 'replies':
        return AppRepository.cachedMyReplies();
      default:
        return const [];
    }
  }

  Future<List<ThreadRow>> _fetch() {
    switch (widget.kind) {
      case 'favorites':
        return _repo.myFavorites();
      case 'likes':
        return _repo.myLikes();
      case 'history':
        return _repo.history();
      case 'threads':
        return _repo.myThreads();
      case 'replies':
        return _repo.myReplies();
      default:
        return Future.value(const <ThreadRow>[]);
    }
  }

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _items = _cached();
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
      final items = await _fetch();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _updating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_items.isEmpty) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: Column(
        children: [
          if (_updating) const DataUpdatingBanner(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const LoadingView()
                  : _error != null
                      ? ErrorView(message: _error!, onRetry: _load)
                      : _items.isEmpty
                          ? EmptyState(message: '暂无$_title')
                          : ListView.separated(
                              itemCount: _items.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (_, i) => ThreadTile(thread: _items[i]),
                            ),
            ),
          ),
        ],
      ),
    );
  }
}
