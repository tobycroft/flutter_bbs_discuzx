import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../state/auth_controller.dart';
import '../ui/screens/admin_screen.dart';
import '../ui/screens/forum_directory_screen.dart';
import '../ui/screens/forum_screen.dart';
import '../ui/screens/forum_submenu_screen.dart';
import '../ui/screens/guestbook_screen.dart';
import '../ui/screens/home_screen.dart';
import '../ui/screens/login_screen.dart';
import '../ui/screens/my_list_screen.dart';
import '../ui/screens/moderation_screen.dart';
import '../ui/screens/notifications_screen.dart';
import '../ui/screens/post_thread_screen.dart';
import '../ui/screens/predownload_settings_screen.dart';
import '../ui/screens/profile_screen.dart';
import '../ui/screens/proxy_screen.dart';
import '../ui/screens/register_screen.dart';
import '../ui/screens/search_screen.dart';
import '../ui/screens/system_info_screen.dart';
import '../ui/screens/thread_screen.dart';
import '../ui/screens/user_space_screen.dart';
import '../ui/widgets/app_scaffold.dart';
import '../ui/widgets/common.dart';

GoRouter createAppRouter(WidgetRef ref, Listenable refresh) {
  AuthState auth() => ref.read(authProvider);

  String? guard(BuildContext context, GoRouterState state) {
    final location = state.matchedLocation;
    final current = auth();
    if (location == '/login' || location == '/register') {
      if (current.isLogin &&
          safeRedirect(state.uri.queryParameters['redirect']) == null) {
        return '/';
      }
      return null;
    }
    if (location.startsWith('/admin') || location.startsWith('/moderation')) {
      if (!current.isLogin) {
        return '/login?redirect=${Uri.encodeComponent(state.uri.toString())}';
      }
      if (location.startsWith('/admin') && !current.isAdmin) return '/';
      if (location.startsWith('/moderation') && !current.canModerate) return '/';
      return null;
    }
    // /me 允许游客进入（未登录时显示登录入口与代理设置）。
    const authRoutes = {'/notifications', '/post'};
    if ((authRoutes.contains(location) || location.startsWith('/me/list/')) &&
        !current.isLogin) {
      return '/login?redirect=${Uri.encodeComponent(state.uri.toString())}';
    }
    return null;
  }

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: guard,
    routes: <RouteBase>[
      ShellRoute(
        builder: (context, state, child) => AppScaffold(child: child),
        routes: [
          GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: '/forums',
            builder: (_, state) => ForumDirectoryScreen(
              initialTab: state.uri.queryParameters['tab'] == 'favorites' ? 1 : 0,
            ),
          ),
          GoRoute(
            path: '/forums/submenu',
            builder: (_, state) =>
                ForumSubmenuScreen(forum: state.extra as Forum),
          ),
          GoRoute(path: '/forum/:fid', builder: (_, state) =>
              ForumScreen(fid: int.tryParse(state.pathParameters['fid'] ?? '') ?? 0)),
          GoRoute(
            path: '/search',
            builder: (_, state) => SearchScreen(
              initialKeyword: state.uri.queryParameters['keyword'] ?? '',
            ),
          ),
          GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
          GoRoute(path: '/me', builder: (_, _) => const ProfileScreen()),
          GoRoute(
            path: '/me/list/:kind',
            builder: (_, state) => MyListScreen(
              kind: state.pathParameters['kind'] ?? '',
            ),
          ),
          GoRoute(path: '/admin', builder: (_, _) => const AdminScreen()),
          GoRoute(path: '/moderation', builder: (_, _) => const ModerationScreen()),
          GoRoute(path: '/guestbook', builder: (_, _) => const GuestbookScreen()),
        ],
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (_, _) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/thread/:tid',
        builder: (_, state) => ThreadScreen(
          tid: int.tryParse(state.pathParameters['tid'] ?? '') ?? 0,
          authorOnly: state.uri.queryParameters['author'] == '1',
        ),
      ),
      GoRoute(
        path: '/post',
        builder: (_, state) => PostThreadScreen(
          initialFid: int.tryParse(state.uri.queryParameters['fid'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/space/:uid',
        builder: (_, state) => UserSpaceScreen(
          uid: int.tryParse(state.pathParameters['uid'] ?? '') ?? 0,
        ),
      ),
      GoRoute(
        path: '/proxy',
        builder: (_, _) => const ProxyScreen(),
      ),
      GoRoute(
        path: '/predownload-settings',
        builder: (_, _) => const PreDownloadSettingsScreen(),
      ),
      GoRoute(
        path: '/system-info',
        builder: (_, _) => const SystemInfoScreen(),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('页面不存在')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('找不到页面：${state.uri}'),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => context.go('/'), child: const Text('回到首页')),
          ],
        ),
      ),
    ),
  );
}
