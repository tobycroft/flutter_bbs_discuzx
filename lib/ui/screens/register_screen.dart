import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';
import '../widgets/common.dart';
import '../widgets/turnstile_widget.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  String _turnstileToken = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    // 进入注册页即刷新站点开关，避免等提交后才收到「注册已关闭」的提示。
    Future.microtask(() => ref.read(siteProvider.notifier).loadSite());
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _goLogin() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    final redirect = safeRedirect(
      GoRouterState.of(context).uri.queryParameters['redirect'],
    );
    if (redirect == null) {
      context.push('/login');
    } else {
      context.push(
        '/login?redirect=${Uri.encodeComponent(redirect)}',
      );
    }
  }

  Future<void> _submit() async {
    if (!ref.read(siteProvider).info.registrationEnabled) return;
    if (_username.text.trim().length < 3 || _password.text.length < 6) {
      showToast(context, '用户名至少 3 位、密码至少 6 位', error: true);
      return;
    }
    setState(() => _error = null);
    final token = _turnstileToken.isNotEmpty
        ? _turnstileToken
        : await TurnstileChallenge.request(context);
    if (!mounted || token == null || token.isEmpty) return;
    _turnstileToken = token;
    try {
      await ref.read(authProvider.notifier).register(
            username: _username.text.trim(),
            password: _password.text,
            turnstileToken: token,
          );
      if (!mounted) return;
      final redirect = safeRedirect(
        GoRouterState.of(context).uri.queryParameters['redirect'],
      );
      context.go(redirect ?? '/');
    } catch (e) {
      if (!mounted) return;
      _turnstileToken = '';
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = ref.watch(authProvider).busy;
    final registrationEnabled = ref.watch(siteProvider).info.registrationEnabled;
    return Scaffold(
      appBar: AppBar(title: const Text('注册')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!registrationEnabled) ...[
                  Icon(Icons.lock_outline_rounded,
                      size: 48, color: scheme.onSurfaceVariant),
                  const SizedBox(height: 12),
                  Text('注册已关闭',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text('当前站点未开放注册，请联系管理员。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _goLogin,
                    child: const Text('返回登录'),
                  ),
                ] else ...[
                  Text('注册新账号',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                      labelText: '用户名（3~20 字符）',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '密码（至少 6 位）',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_error!,
                          style: TextStyle(
                              fontSize: 13, color: scheme.onErrorContainer)),
                    ),
                  ],
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: busy ? null : _submit,
                    child: Text(busy ? '注册中…' : '注 册'),
                  ),
                  TextButton(
                    onPressed: _goLogin,
                    child: const Text('已有账号？去登录'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
