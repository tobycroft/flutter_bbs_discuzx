import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'config/theme.dart';
import 'core/predownload_engine.dart';
import 'data/repositories.dart';
import 'router/app_router.dart';
import 'state/auth_controller.dart';
import 'state/notification_stream.dart';
import 'state/predownload_controller.dart';
import 'state/site_controller.dart';
import 'state/update_controller.dart';
import 'ui/widgets/update_dialog.dart';

class BbsApp extends ConsumerStatefulWidget {
  const BbsApp({super.key});

  @override
  ConsumerState<BbsApp> createState() => _BbsAppState();
}

class _BbsAppState extends ConsumerState<BbsApp>
    with WidgetsBindingObserver {
  final ValueNotifier<int> _authTick = ValueNotifier(0);
  late final GoRouter _router;
  bool _prefetchStarted = false;
  String _prefetchScope = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _router = createAppRouter(ref, _authTick);
    ref.read(updateProvider.notifier).scheduleAutoCheck();
    _startPrefetchIfReady(ref.read(authProvider));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切回前台时主动检查论坛是否有新内容并立即预下载。
    if (state == AppLifecycleState.resumed) _startPreDownload();
  }

  void _startPrefetchIfReady(AuthState auth) {
    if (auth.initializing) return;
    final scope = AppRepository.scopePrefix();
    if (_prefetchStarted && _prefetchScope == scope) return;
    _prefetchStarted = true;
    _prefetchScope = scope;
    unawaited(AppRepository.prefetchHomeAndForums(ref.read(repositoryProvider)));
    _startPreDownload();
  }

  void _startPreDownload() {
    final auth = ref.read(authProvider);
    final settings = ref.read(preDownloadProvider);
    // 必须等登录态与设置都恢复完成，避免把缓存写到错误的账号域。
    if (auth.initializing || !settings.restored || !settings.enabled) return;
    unawaited(PreDownloadEngine.instance.maybeRun(
      ref.read(repositoryProvider),
      settings,
      isStillEnabled: () => ref.read(preDownloadProvider).enabled,
    ));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Riverpod 3 要求 ref.listen 在 build 中注册；登录态恢复或切换后
    // 主动把首页与全部可访问板块缓存到用户打开页面之前。
    ref.listen(authProvider, (previous, next) {
      if (previous?.uid != next.uid) {
        _prefetchStarted = false;
      }
      _startPrefetchIfReady(next);
      if (previous?.isLogin != next.isLogin ||
          previous?.isAdmin != next.isAdmin ||
          previous?.canModerate != next.canModerate) {
        _authTick.value++;
      }
    });
    // 设置恢复完成或主开关/细节变更时，立即触发一次主动预下载。
    ref.listen(preDownloadProvider, (previous, next) {
      if (!next.enabled) return;
      if (previous == null ||
          !previous.restored ||
          !previous.enabled ||
          previous.threadEnabled != next.threadEnabled ||
          previous.imageEnabled != next.imageEnabled ||
          previous.concurrency != next.concurrency) {
        _startPreDownload();
      }
    });

    // 常驻监听登录态并维护通知 SSE 长连接。
    ref.watch(notificationStreamProvider);
    final site = ref.watch(siteProvider);
    final auth = ref.watch(authProvider);

    return MaterialApp.router(
      title: site.info.siteName,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(oled: site.oledOptimized),
      themeMode: site.themeMode,
      routerConfig: _router,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        return Stack(
          children: [
            if (auth.initializing)
              const Directionality(
                textDirection: TextDirection.ltr,
                child: Scaffold(body: Center(child: CircularProgressIndicator())),
              )
            else
              child ?? const SizedBox.shrink(),
            const UpdatePromptOverlay(),
          ],
        );
      },
    );
  }
}
