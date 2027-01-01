import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/auth_controller.dart';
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
  final _turnstile = TurnstileController();
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _turnstile.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_username.text.trim().length < 3 || _password.text.length < 6) {
      showToast(context, '用户名至少 3 位、密码至少 6 位', error: true);
      return;
    }
    final token = _turnstile.current;
    if (token.isEmpty) {
      showToast(context, '请完成人机验证', error: true);
      return;
    }
    setState(() => _error = null);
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
      setState(() => _error = '$e');
      await _turnstile.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = ref.watch(authProvider).busy;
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
                TurnstileWidget(controller: _turnstile),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!,
                        style: TextStyle(fontSize: 13, color: scheme.onErrorContainer)),
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: busy ? null : _submit,
                  child: Text(busy ? '注册中…' : '注 册'),
                ),
                TextButton(
                  onPressed: () {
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
                  },
                  child: const Text('已有账号？去登录'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
