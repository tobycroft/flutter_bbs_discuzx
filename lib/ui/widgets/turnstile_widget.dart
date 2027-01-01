import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../config/api_config.dart';

/// 手机端 Turnstile 状态：token 由 WebView 内的挑战页通过 JS 通道回传。
/// Cloudflare Turnstile 无原生移动端 SDK，因此加载本站托管的挑战页获取 token。
class TurnstileController {
  final ValueNotifier<String> token = ValueNotifier<String>('');
  WebViewController? _webViewController;

  String get current => token.value;

  void attach(WebViewController controller) => _webViewController = controller;

  /// 挑战过期或提交失败后重新加载控件。
  Future<void> reset() async {
    token.value = '';
    try {
      await _webViewController?.reload();
    } catch (_) {}
  }

  void dispose() => token.dispose();
}

/// 嵌入登录/注册/搜索页的 Cloudflare Turnstile 控件。
class TurnstileWidget extends StatefulWidget {
  const TurnstileWidget({
    super.key,
    required this.controller,
    this.height = 84,
  });

  final TurnstileController controller;
  final double height;

  @override
  State<TurnstileWidget> createState() => _TurnstileWidgetState();
}

class _TurnstileWidgetState extends State<TurnstileWidget> {
  WebViewController? _webViewController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_webViewController != null || WebViewPlatform.instance == null) return;
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light';
    final url = '${ApiConfig.baseUrl}/auth/turnstile/challenge?theme=$theme';
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(scheme.surfaceContainerHighest)
      ..addJavaScriptChannel(
        'TurnstileBridge',
        onMessageReceived: (JavaScriptMessage message) {
          final value = message.message.trim();
          if (value != widget.controller.token.value) {
            widget.controller.token.value = value;
          }
        },
      )
      ..loadRequest(Uri.parse(url));
    _webViewController = controller;
    widget.controller.attach(controller);
  }

  @override
  void didUpdateWidget(covariant TurnstileWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller && _webViewController != null) {
      widget.controller.attach(_webViewController!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: _webViewController == null
          ? const SizedBox.shrink()
          : WebViewWidget(controller: _webViewController!),
    );
  }
}

/// 按需人机验证：点击提交按钮后才创建 WebView 挑战，拿到 token 后自动关闭弹窗。
/// 用户取消时返回 null，不会在页面初始加载时请求挑战页。
class TurnstileChallenge {
  static Future<String?> request(BuildContext context) async {
    final controller = TurnstileController();
    String? result;
    void listener() {
      final token = controller.current;
      if (token.isEmpty || result != null) return;
      result = token;
      controller.token.removeListener(listener);
      if (context.mounted) Navigator.of(context).maybePop();
    }

    controller.token.addListener(listener);
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('人机验证'),
        content: SizedBox(
          width: 320,
          height: 96,
          child: TurnstileWidget(controller: controller, height: 96),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    controller.token.removeListener(listener);
    controller.dispose();
    return result;
  }
}
