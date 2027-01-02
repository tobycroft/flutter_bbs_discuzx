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

class _BbsAppState extends ConsumerState<BbsApp> {
  final ValueNotifier<int> _authTick = ValueNotifier(0);
  late final GoRouter _router;
  bool _prefetchStarted = false;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(ref, _authTick);
    ref.read(updateProvider.notifier).scheduleAutoCheck();
    // 登录态恢复后立刻并发刷新首页与版块目录，与页面自身刷新共享请求。
    ref.listen(authProvider, (previous, next) => _startPrefetchIfReady(next.initializing));
    // 主开关或细节设置变更时立即触发一次后台预下载（未开启或内容未更新会自动跳过）。
    ref.listen(preDownloadProvider, (previous, next) {
      if (!next.enabled) return;
      if (previous == null ||
          !previous.enabled ||
          previous.threadEnabled != next.threadEnabled ||
          previous.imageEnabled != next.imageEnabled ||
          previous.concurrency != next.concurrency) {
        _startPreDownload();
      }
    });
    _startPrefetchIfReady(ref.read(authProvider).initializing);
  }

  void _startPrefetchIfReady(bool initializing) {
    if (_prefetchStarted || initializing) return;
    _prefetchStarted = true;
    unawaited(AppRepository.prefetchHomeAndForums(ref.read(repositoryProvider)));
    _startPreDownload();
  }

  void _startPreDownload() {
    final settings = ref.read(preDownloadProvider);
    if (!settings.enabled) return;
    unawaited(PreDownloadEngine.instance.maybeRun(
      ref.read(repositoryProvider),
      settings,
      isStillEnabled: () => ref.read(preDownloadProvider).enabled,
    ));
  }

  @override
  void dispose() {
    _authTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (previous, next) {
      if (previous?.isLogin != next.isLogin ||
          previous?.isAdmin != next.isAdmin ||
          previous?.canModerate != next.canModerate) {
        _authTick.value++;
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
