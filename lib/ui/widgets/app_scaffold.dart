import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';

/// 带底部导航的主壳：管理入口只在当前账号具备管理员权限时出现。
class AppScaffold extends ConsumerWidget {
  const AppScaffold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final site = ref.watch(siteProvider);
    final path = GoRouterState.of(context).matchedLocation;

    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home_rounded),
        label: '首页',
      ),
      const NavigationDestination(
        icon: Icon(Icons.forum_outlined),
        selectedIcon: Icon(Icons.forum_rounded),
        label: '版块',
      ),
      const NavigationDestination(
        icon: Icon(Icons.search_rounded),
        label: '搜索',
      ),
      NavigationDestination(
        icon: Badge(
          isLabelVisible: site.unreadNotify > 0,
          label: Text('${site.unreadNotify > 99 ? '99+' : site.unreadNotify}'),
          child: const Icon(Icons.notifications_none_rounded),
        ),
        selectedIcon: const Icon(Icons.notifications_rounded),
        label: '通知',
      ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline_rounded),
        selectedIcon: Icon(Icons.person_rounded),
        label: '我的',
      ),
      if (auth.isAdmin)
        const NavigationDestination(
          icon: Icon(Icons.admin_panel_settings_outlined),
          selectedIcon: Icon(Icons.admin_panel_settings_rounded),
          label: '管理',
        ),
    ];

    final routes = <String>[
      '/',
      '/forums',
      '/search',
      '/notifications',
      '/me',
      if (auth.isAdmin) '/admin',
    ];

    int selected = 0;
    for (var i = 0; i < routes.length; i++) {
      if (path == routes[i] ||
          (i == 1 && (path.startsWith('/forums') || path.startsWith('/forum/')))) {
        selected = i;
        break;
      }
      if (i == 3 && path.startsWith('/notifications')) selected = i;
      if (i == 4 && (path.startsWith('/me') || path.startsWith('/space/'))) selected = i;
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) {
          final target = routes[index];
          if (target == '/notifications') {
            if (!auth.isLogin) {
              // 登录作为独立的推送页打开，返回键回到触发登录前的页面。
              context.push('/login?redirect=${Uri.encodeComponent(target)}');
              return;
            }
          }
          context.go(target);
        },
        destinations: destinations,
      ),
    );
  }
}
