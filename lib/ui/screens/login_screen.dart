import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../state/auth_controller.dart';
import '../widgets/animated_image.dart';
import '../widgets/common.dart';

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
  late final AppRepository _repo;
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();
  CaptchaData _captchaData = const CaptchaData();
  bool _loadingCaptcha = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _loadCaptcha();
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    setState(() {
      _loadingCaptcha = true;
      _error = null;
    });
    try {
      final data = await _repo.captcha();
      if (!mounted) return;
      setState(() {
        _captchaData = data;
        _captcha.clear();
        _loadingCaptcha = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCaptcha = false;
        _error = '验证码加载失败：$e';
      });
    }
  }

  Future<void> _submit() async {
    if (_username.text.trim().isEmpty ||
        _password.text.isEmpty ||
        _captcha.text.trim().isEmpty) {
      showToast(context, '请填写用户名、密码和验证码', error: true);
      return;
    }
    setState(() => _error = null);
    try {
      await ref.read(authProvider.notifier).login(
            username: _username.text.trim(),
            password: _password.text,
            captchaId: _captchaData.id,
            captchaCode: _captcha.text.trim(),
          );
      if (!mounted) return;
      final redirect = safeRedirect(
        GoRouterState.of(context).uri.queryParameters['redirect'],
      );
      context.go(redirect ?? '/');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
      await _loadCaptcha();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = ref.watch(authProvider).busy;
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
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _captcha,
                        maxLength: 4,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '验证码（4帧字符）',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _loadingCaptcha
                        ? const SizedBox(
                            width: 100,
                            height: 46,
                            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : CaptchaImage(
                            image: _captchaData.image,
                            onTap: _loadCaptcha,
                          ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('依次记住每帧字符（共 4 位），点击图片可刷新',
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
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
                    ),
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
