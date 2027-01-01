import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../state/auth_controller.dart';
import '../../state/site_controller.dart';
import '../widgets/animated_image.dart';
import '../widgets/common.dart';
import '../widgets/turnstile_widget.dart';

class CaptchaImage extends StatelessWidget {
  const CaptchaImage({super.key, required this.image, this.onTap});

  final String image;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget content;
    if (image.startsWith('data:') && image.contains('base64,')) {
      final b64 = image.split('base64,').last;
      try {
        content = AnimatedImage(
          bytes: base64Decode(b64),
          height: 44,
          width: 96,
          fit: BoxFit.contain,
          placeholder: (_) => const SizedBox(width: 96, height: 44),
          errorBuilder: (_, _) => Icon(Icons.refresh_rounded, color: scheme.primary),
        );
      } catch (_) {
        content = Icon(Icons.refresh_rounded, color: scheme.primary);
      }
    } else {
      content = Icon(Icons.refresh_rounded, color: scheme.primary);
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        width: 100,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: content,
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  String _turnstileToken = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    // 进入登录页即刷新站点开关，避免等提交后才收到「登录已关闭」的提示。
    Future.microtask(() => ref.read(siteProvider.notifier).loadSite());
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      showToast(context, '请填写用户名和密码', error: true);
      return;
    }
    setState(() => _error = null);
    // 只有点击登录按钮后才创建 Turnstile 挑战，不进入页面就加载。
    final token = _turnstileToken.isNotEmpty
        ? _turnstileToken
        : await TurnstileChallenge.request(context);
    if (!mounted || token == null || token.isEmpty) return;
    _turnstileToken = token;
    try {
      await ref.read(authProvider.notifier).login(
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
    final site = ref.watch(siteProvider).info;
    return Scaffold(
      appBar: AppBar(title: const Text('登录')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.forum_rounded, size: 52, color: scheme.primary),
                const SizedBox(height: 12),
                Text('登录社区',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('手机端控制台 · 与电脑端登录互不挤下线',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                if (!site.loginEnabled) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('登录已关闭，仅管理员可登录。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: scheme.onErrorContainer)),
                  ),
                ],
                const SizedBox(height: 26),
                TextField(
                  controller: _username,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _password,
                  obscureText: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '密码',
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
                        style: TextStyle(fontSize: 13, color: scheme.onErrorContainer)),
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: busy ? null : _submit,
                  child: Text(busy ? '登录中…' : '登 录'),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('还没有账号？',
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                    if (site.registrationEnabled)
                      TextButton(
                        onPressed: () {
                          final redirect = safeRedirect(
                            GoRouterState.of(context).uri.queryParameters['redirect'],
                          );
                          if (redirect == null) {
                            context.push('/register');
                          } else {
                            context.push(
                              '/register?redirect=${Uri.encodeComponent(redirect)}',
                            );
                          }
                        },
                        child: const Text('立即注册'),
                      )
                    else
                      Text('注册已关闭',
                          style: TextStyle(
                              fontSize: 13, color: scheme.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 12),
                Text('登录渠道：${ApiConfig.loginChannel}（手机端）',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: scheme.outline)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
