import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'config/theme.dart';
import 'router/app_router.dart';
import 'state/auth_controller.dart';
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

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(ref, _authTick);
    ref.read(updateProvider.notifier).scheduleAutoCheck();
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

    final site = ref.watch(siteProvider);
    final auth = ref.watch(authProvider);

    return MaterialApp.router(
      title: site.info.siteName,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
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
