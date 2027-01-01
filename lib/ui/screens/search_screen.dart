import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/search_history.dart';
import '../widgets/common.dart';
import '../widgets/turnstile_widget.dart';

/// 点击搜索时按需弹出 Turnstile 验证，平时不显示验证控件。
typedef TurnstileVerifier = Future<String?> Function(BuildContext context);

/// 搜索页：历史记录/结果在上方，搜索框固定在底部 Dock 栏上方。
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({
    super.key,
    this.initialKeyword = '',
    this.initialTurnstileToken = '',
    this.verifyTurnstile,
  });

  final String initialKeyword;
  final String initialTurnstileToken;
  final TurnstileVerifier? verifyTurnstile;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final AppRepository _repo;
  late final SearchHistoryStore _historyStore;
  final _controller = TextEditingController();
  bool _initialSearchDone = false;
  bool _verifying = false;
  String _turnstileToken = '';
  List<String> _history = [];
  List<ThreadRow> _results = [];
  String _keyword = '';
  int _beforeTid = 0;
  bool _searched = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _historyStore = ref.read(searchHistoryProvider);
    _turnstileToken = widget.initialTurnstileToken;
    _controller.addListener(_onTextChanged);
    _loadHistory();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialSearchDone && widget.initialKeyword.trim().isNotEmpty) {
      _initialSearchDone = true;
      _search(keyword: widget.initialKeyword);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    // 仅在「有无输入」切换时重建，用于显示/隐藏清空按钮。
    if (_hadText != _controller.text.isNotEmpty) {
      _hadText = _controller.text.isNotEmpty;
      setState(() {});
    }
  }

  bool _hadText = false;

  Future<void> _loadHistory() async {
    final items = await _historyStore.load();
    if (!mounted) return;
    setState(() => _history = items);
  }

  Future<void> _removeHistory(String keyword) async {
    final items = await _historyStore.remove(keyword);
    if (!mounted) return;
    setState(() => _history = items);
  }

  Future<void> _clearHistory() async {
    final items = await _historyStore.clear();
    if (!mounted) return;
    setState(() => _history = items);
  }

  /// 弹出按需验证弹窗；Turnstile 成功后自动关闭并返回 token。
  Future<String?> _showTurnstileDialog() async {
    final controller = TurnstileController();
    String? result;
    void listener() {
      final token = controller.current;
      if (token.isEmpty || result != null) return;
      result = token;
      controller.token.removeListener(listener);
      if (mounted) Navigator.of(context).maybePop();
    }

    controller.token.addListener(listener);
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('人机验证'),
        content: SizedBox(
          width: 320,
          height: 96,
          child: TurnstileWidget(controller: controller, height: 96),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    controller.token.removeListener(listener);
    controller.dispose();
    return result;
  }

  Future<String?> _ensureTurnstileToken() async {
    if (_turnstileToken.isNotEmpty) return _turnstileToken;
    if (_verifying) return null;
    _verifying = true;
    try {
      final token = widget.verifyTurnstile != null
          ? await widget.verifyTurnstile!.call(context)
          : await _showTurnstileDialog();
      if (!mounted || token == null || token.isEmpty) return null;
      _turnstileToken = token;
      return token;
    } finally {
      _verifying = false;
    }
  }

  Future<void> _search({String? keyword}) async {
    final kw = (keyword ?? _controller.text).trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (_controller.text != kw) {
      _controller.value = TextEditingValue(
        text: kw,
        selection: TextSelection.collapsed(offset: kw.length),
      );
    }
    final token = await _ensureTurnstileToken();
    if (token == null) return;
    await _performSearch(kw, token, reset: true);
  }

  Future<void> _performSearch(String kw, String token, {required bool reset}) async {
    setState(() {
      _hadText = true;
      _keyword = kw;
      _searched = true;
      _loading = reset;
      _loadingMore = !reset;
      _error = null;
      if (reset) {
        _results = [];
        _hasMore = false;
        _beforeTid = 0;
      }
    });
    if (reset) {
      final history = await _historyStore.record(kw);
      if (mounted) setState(() => _history = history);
    }
    try {
      final res = await _repo.searchAll(kw,
          beforeTid: reset ? 0 : _beforeTid, turnstileToken: token);
      if (!mounted) return;
      setState(() {
        _results = reset ? res.list : [..._results, ...res.list];
        _hasMore = res.hasMore;
        if (res.list.isNotEmpty) _beforeTid = res.list.last.tid;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
        _loadingMore = false;
      });
      if ('$e'.contains('人机验证')) _turnstileToken = '';
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _keyword.isEmpty || _beforeTid <= 0) return;
    final token = await _ensureTurnstileToken();
    if (token == null) return;
    await _performSearch(_keyword, token, reset: false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索'),
        actions: [
          if (!_searched && _history.isNotEmpty)
            IconButton(
              tooltip: '清空搜索历史',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _clearHistory,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildContent()),
          _buildBottomSearchBar(scheme),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_loading) return const LoadingView();
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: () => _search());
    }
    if (!_searched) return _buildHistory();
    if (_results.isEmpty) return const EmptyState(message: '没有找到匹配的主题');

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels >= n.metrics.maxScrollExtent - 120 &&
            _hasMore &&
            !_loadingMore) {
          _loadMore();
        }
        return false;
      },
      child: ListView.separated(
        itemCount: _results.length + (_loadingMore || _hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (_, i) {
          if (i >= _results.length) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return ThreadTile(thread: _results[i]);
        },
      ),
    );
  }

  Widget _buildHistory() {
    if (_history.isEmpty) {
      return const EmptyState(
        icon: Icons.search_rounded,
        message: '在下方输入关键词开始搜索',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '搜索历史',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: _clearHistory,
              child: const Text('清空'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _history
              .map(
                (kw) => InputChip(
                  label: Text(kw),
                  onPressed: () => _search(keyword: kw),
                  onDeleted: () => _removeHistory(kw),
                  visualDensity: VisualDensity.compact,
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _buildBottomSearchBar(ColorScheme scheme) {
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: '搜索主题标题',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: scheme.surfaceContainerHighest,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: _hadText
                    ? IconButton(
                        tooltip: '清空输入',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _controller.clear();
                          FocusScope.of(context).requestFocus();
                        },
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _search, child: const Text('搜索')),
        ],
      ),
    );
  }
}
