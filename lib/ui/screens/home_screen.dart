import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/predownload_engine.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../../state/predownload_controller.dart';
import '../../state/site_controller.dart';
import '../widgets/animated_image.dart';
import '../widgets/common.dart';
import '../widgets/display_mode.dart';

/// 将播放条上的横向触点位置换算为轮播图索引（从左至右均分）。
int bannerIndexFromX(double localX, double width, int count) {
  if (count <= 0 || width <= 0) return 0;
  final ratio = (localX / width).clamp(0.0, 1.0);
  return (ratio * count).floor().clamp(0, count - 1);
}

/// 首页：顶部可左右滑动的轮播图（图片与 title 随动、点击进入主题），
/// 下方为新贴列表，滚动接近底部时自动加载下一页（无限加载）。
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppRepository _repo;
  final ScrollController _scroll = ScrollController();
  final PageController _page = PageController(viewportFraction: 0.92);
  Timer? _autoPlay;

  List<BannerItem> _banners = AppRepository.cachedDashboardImages();
  List<ThreadRow> _threads = [];
  int _bannerIndex = 0;
  bool _bannerDragging = false;
  bool _loading = true;
  bool _updating = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  String? _loadMoreError;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    final cached = AppRepository.cachedLatestThreads();
    if (cached != null) {
      _threads = cached.list;
      _hasMore = cached.hasMore;
    } else {
      // 旧版后端未部署 /forum/latest-threads 时使用看板缓存兜底。
      final fallback = AppRepository.cachedDashboardThreads();
      if (fallback.isNotEmpty) {
        _threads = fallback;
        _hasMore = false;
      }
    }
    _loading = _banners.isEmpty && _threads.isEmpty;
    _scroll.addListener(_onScroll);
    _page.addListener(_onBannerPageChanged);
    _autoPlay = Timer.periodic(const Duration(seconds: 4), (_) => _nextBanner());
    _load();
  }

  @override
  void dispose() {
    _autoPlay?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _page.removeListener(_onBannerPageChanged);
    _page.dispose();
    super.dispose();
  }

  void _onBannerPageChanged() {
    if (!_page.hasClients) return;
    final current = _page.page?.round() ?? 0;
    if (current != _bannerIndex && mounted) {
      setState(() => _bannerIndex = current);
    }
  }

  void _nextBanner() {
    if (_banners.length < 2 || _bannerDragging || !mounted || !_page.hasClients) {
      return;
    }
    final next = ((_page.page?.round() ?? 0) + 1) % _banners.length;
    _page.animateToPage(
      next,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    );
  }

  /// 拖动底部播放条时，按触点所在的段直接切换上方轮播图。
  void _selectBannerAt(Offset globalPosition, BuildContext stripContext) {
    if (_banners.isEmpty) return;
    final box = stripContext.findRenderObject() as RenderBox?;
    if (box == null || box.size.width <= 0) return;
    final localX = box.globalToLocal(globalPosition).dx;
    final index = bannerIndexFromX(localX, box.size.width, _banners.length);
    if (_page.hasClients) {
      _page.jumpToPage(index);
    }
    if (index != _bannerIndex && mounted) {
      setState(() => _bannerIndex = index);
    }
  }

  void _onScroll() {
    if (_loading || _loadingMore || !_hasMore || _error != null) return;
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 320) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _updating = true;
      _loading = _banners.isEmpty && _threads.isEmpty;
      _error = null;
      _loadMoreError = null;
    });
    try {
      final results = await Future.wait([
        _repo.dashboardImages(),
        _repo.latestThreads(limit: 20),
      ]);
      if (!mounted) return;
      final banners = results[0] as List<BannerItem>;
      final firstPage = results[1] as ThreadPage;
      setState(() {
        _banners = banners;
        _threads = firstPage.list;
        _hasMore = firstPage.hasMore;
        _bannerIndex = 0;
        _loading = false;
        _updating = false;
      });
      if (_page.hasClients) {
        _page.jumpToPage(0);
      }
      // 首页一有新内容就主动预下载帖子详情与图片，不等用户点开才被动缓存。
      _triggerPreDownload(firstPage.list);
    } catch (e) {
      // 后端新接口尚未部署时（/:fid 捕获并返回「fid 参数错误」），
      // 降级展示看板最新主题，保证首页可用；新接口上线后自动恢复无限加载。
      if ('$e'.contains('fid 参数错误')) {
        try {
          final banners = await _repo.dashboardImages();
          final fallback = await _repo.dashboardThreads();
          if (!mounted) return;
          setState(() {
            _banners = banners;
            _threads = fallback;
            _hasMore = false;
            _bannerIndex = 0;
            _loading = false;
            _updating = false;
          });
          _triggerPreDownload(fallback);
          return;
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        // 有上次缓存时保留内容，仅在没有可展示数据时才显示整页错误。
        if (_banners.isEmpty && _threads.isEmpty) _error = '$e';
        _loading = false;
        _updating = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _threads.isEmpty) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final last = _threads.last;
      final page = await _repo.latestThreads(
        beforeDateline: last.dateline == null ? '' : '${last.dateline}',
        beforeTid: last.tid,
      );
      if (!mounted) return;
      setState(() {
        _threads.addAll(page.list);
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      _triggerPreDownloadForThreads(page.list);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = '$e';
      });
    }
  }

  /// 首页刷新拿到最新列表后，立即在后台按指纹增量预下载帖子详情与图片。
  void _triggerPreDownload(List<ThreadRow> rows) {
    final settings = ref.read(preDownloadProvider);
    if (!settings.enabled || !settings.threadEnabled || rows.isEmpty) return;
    unawaited(PreDownloadEngine.instance.maybeRun(
      _repo,
      settings,
      homeRows: rows,
      isStillEnabled: () => ref.read(preDownloadProvider).enabled,
    ));
  }

  /// 首页向下翻页加载的新帖同样即时加入主动预下载队列。
  void _triggerPreDownloadForThreads(List<ThreadRow> rows) {
    final settings = ref.read(preDownloadProvider);
    if (!settings.enabled || !settings.threadEnabled || rows.isEmpty) return;
    unawaited(PreDownloadEngine.instance.runForThreads(
      _repo,
      settings,
      rows.map((r) => r.tid),
      isStillEnabled: () => ref.read(preDownloadProvider).enabled,
    ));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.isLogin != next.isLogin) {
        _load();
      }
    });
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
                  child: AnimatedImage(
                    url: site.info.siteLogo,
                    width: 28,
                    height: 28,
                    fit: BoxFit.cover,
                    placeholder: (_) => const SizedBox(width: 28, height: 28),
                    errorBuilder: (_, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            Flexible(
              child: Text(site.info.siteName, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: [
          if (auth.isAdmin)
            IconButton(
              tooltip: '管理后台',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () => context.push('/admin'),
            ),
          const DisplayModeMenuButton(),
          if (auth.isLogin)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => context.push('/me'),
                child: Avatar(url: auth.avatarUrl, name: auth.username, radius: 16),
              ),
            )
          else
            TextButton(
              onPressed: () => context.push('/login'),
              child: const Text('登录'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_updating) const DataUpdatingBanner(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await _load();
                await ref.read(siteProvider.notifier).loadSite();
              },
              child: _loading
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        LoadingView(),
                      ],
                    )
                  : _error != null
                      ? ErrorView(message: _error!, onRetry: _load)
                      : _buildContent(context, scheme),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context, ColorScheme scheme) {
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (_banners.isNotEmpty) ...[
          _buildCarousel(context, scheme),
          const SizedBox(height: 4),
        ],
        const SectionHeader(title: '新贴'),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: _threads.map((t) => ThreadTile(thread: t)).toList(),
          ),
        ),
        _buildLoadFooter(scheme),
      ],
    );
  }

  Widget _buildCarousel(BuildContext context, ColorScheme scheme) {
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: Listener(
            onPointerDown: (_) => _bannerDragging = true,
            onPointerUp: (_) => _bannerDragging = false,
            onPointerCancel: (_) => _bannerDragging = false,
            child: PageView.builder(
              controller: _page,
              itemCount: _banners.length,
              onPageChanged: (index) => _bannerIndex = index,
              itemBuilder: (context, index) =>
                  _bannerCard(context, _banners[index], scheme),
            ),
          ),
        ),
        _buildBannerStrip(scheme),
      ],
    );
  }

  /// 独立出来的横向播放条：每张轮播图占一段（显示该图的一小部分），
  /// 从左排到右组成一条；手指按住左右拖动即可切换上方图片。
  Widget _buildBannerStrip(ColorScheme scheme) {
    final count = _banners.length;
    if (count < 2) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: SizedBox(
        height: 44,
        child: LayoutBuilder(
          builder: (stripContext, _) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragDown: (d) {
                _bannerDragging = true;
                _selectBannerAt(d.globalPosition, stripContext);
              },
              onHorizontalDragStart: (d) {
                _bannerDragging = true;
                _selectBannerAt(d.globalPosition, stripContext);
              },
              onHorizontalDragUpdate: (d) =>
                  _selectBannerAt(d.globalPosition, stripContext),
              onHorizontalDragEnd: (_) => _bannerDragging = false,
              onHorizontalDragCancel: () => _bannerDragging = false,
              onTapDown: (d) => _selectBannerAt(d.globalPosition, stripContext),
              child: Row(
                children: List.generate(count, (index) {
                  final active = index == _bannerIndex;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: index == count - 1 ? 0 : 3),
                      child: _stripSegment(_banners[index], active, scheme),
                    ),
                  );
                }),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _stripSegment(BannerItem item, bool active, ColorScheme scheme) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedImage(
            url: item.url,
            fit: BoxFit.cover,
            placeholder: (_) =>
                Container(color: scheme.surfaceContainerHighest),
            errorBuilder: (_, _) =>
                Container(color: scheme.surfaceContainerHighest),
          ),
          if (!active)
            Container(color: scheme.scrim.withValues(alpha: 0.45)),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(height: 3, color: scheme.primary),
            ),
        ],
      ),
    );
  }

  Widget _bannerCard(BuildContext context, BannerItem item, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: GestureDetector(
        onTap: () => context.push('/thread/${item.tid}'),
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 172,
                width: double.infinity,
                child: AnimatedImage(
                  url: item.url,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  placeholder: (_) => Container(
                    color: scheme.surfaceContainerHighest,
                    alignment: Alignment.center,
                    child: const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                  errorBuilder: (_, _) => Container(
                    color: scheme.surfaceContainerHighest,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      color: scheme.outline,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadFooter(ColorScheme scheme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: TextButton(
            onPressed: _loadMore,
            child: const Text('加载失败，点击重试'),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            '没有更多了',
            style: TextStyle(fontSize: 12, color: scheme.outline),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }
}
