import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../state/site_controller.dart';
import 'animated_image.dart';

/// 仅允许站内相对路径作为登录后的回跳目标，避免跳回登录页或站外地址。
String? safeRedirect(String? raw) {
  if (raw == null || !raw.startsWith('/') || raw.startsWith('//')) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.path == '/login' || uri.path == '/register') return null;
  return raw;
}

void showToast(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.redAccent : null,
      duration: const Duration(seconds: 2),
    ));
}

/// 顶部紧凑提示条：缓存内容已显示、后台正在拉取最新数据时出现。
class DataUpdatingBanner extends StatelessWidget {
  const DataUpdatingBanner({super.key, this.label = '数据更新中'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      color: scheme.primaryContainer.withValues(alpha: 0.6),
      child: Row(
        children: [
          SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2, color: scheme.primary),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(strokeWidth: 2.5),
              if (message != null) ...[
                const SizedBox(height: 14),
                Text(message!, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ],
          ),
        ),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off_rounded,
                  size: 42, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text(message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium),
              if (onRetry != null) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重试'),
                ),
              ],
            ],
          ),
        ),
      );
}

/// 版块访问门槛不足时的状态页。
/// 未登录时「需要登录」优先于等级门槛，只提供「登录」「返回」；
/// 已登录后才按 User Level 提示门槛，并提供「重试」「返回」。
class AccessDeniedView extends StatelessWidget {
  const AccessDeniedView({
    super.key,
    required this.message,
    required this.needLogin,
    this.onLogin,
    this.onRetry,
    this.onBack,
  });

  final String message;
  final bool needLogin;
  final VoidCallback? onLogin;
  final VoidCallback? onRetry;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              needLogin ? Icons.login_rounded : Icons.lock_outline_rounded,
              size: 42,
              color: scheme.outline,
            ),
            const SizedBox(height: 12),
            Text(message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (needLogin && onLogin != null)
                  FilledButton.icon(
                    onPressed: onLogin,
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('登录'),
                  ),
                if (!needLogin && onRetry != null)
                  OutlinedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('重试'),
                  ),
                if (onBack != null)
                  OutlinedButton.icon(
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('返回'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.icon = Icons.inbox_rounded, this.message = '暂无内容'});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 44, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text(message, style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        ),
      );
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.url, this.name = '', this.radius = 20});

  final String? url;
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final initial = name.isEmpty ? 'U' : name.substring(0, 1).toUpperCase();
    final fallback = Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(initial,
          style: TextStyle(
            color: colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w700,
            fontSize: radius * 0.8,
          )),
    );
    if (url == null || url!.isEmpty || !url!.startsWith('http')) return fallback;
    return ClipOval(
      child: AnimatedImage(
        url: url!,
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        placeholder: (_) => fallback,
        errorBuilder: (_, _) => fallback,
      ),
    );
  }
}

class RichHtml extends ConsumerWidget {
  const RichHtml({
    super.key,
    required this.html,
    this.onImageTap,
    this.fontSize,
  });

  final String html;
  final void Function(String url)? onImageTap;

  /// 覆盖正文字号；为空时跟随「我的」页的正文字号设置。用于设置弹窗实时预览。
  final double? fontSize;

  /// Discuz 帖子正文统一用 <table><tbody><tr><td class="t_f">...</td></tr></tbody></table>
  /// 做版面包裹；flutter_html 3.0.0 会把 <table> 渲染成空白，导致正文与图片一起消失。
  /// 仅剥离这一层固定布局外壳，保留 td.t_f 内的真实内容（含正文中的图片、链接等）。
  static final RegExp _discuzPostWrapper = RegExp(
    r'^\s*<table\b[^>]*>\s*(?:<tbody>\s*)?<tr\b[^>]*>\s*'
    r'<td\b[^>]*class\s*=\s*["\x27][^"\x27]*\bt_f\b[^"\x27]*["\x27][^>]*>'
    r'(.*)'
    r'</td>\s*</tr>\s*(?:</tbody>\s*)?</table>\s*$',
    dotAll: true,
    caseSensitive: false,
  );

  /// Discuz 附件占位标签 `<ignore_js_op>` 仅用于 PC 端 JS 展开，flutter_html 会丢弃其子树。
  static final RegExp _discuzIgnoreJsOp = RegExp(
    r'</?ignore_js_op\s*>',
    caseSensitive: false,
  );

  static final RegExp _htmlTag = RegExp(r'<([a-zA-Z][\w-]*)([^>]*)>');
  static final RegExp _fontSizeAttr = RegExp(
    r'\s+size\s*=\s*(?:"[^"]*"|\x27[^\x27]*\x27|[^\s>]+)',
    caseSensitive: false,
  );
  static final RegExp _styleAttr = RegExp(
    r'\s+style\s*=\s*(["\x27])(.*?)\1',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _fontSizeDecl = RegExp(
    r'^\s*font-size\s*:',
    caseSensitive: false,
  );
  static final RegExp _styleBlock = RegExp(
    r'<style\b[^>]*>.*?</style\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _cssFontSizeDecl = RegExp(
    r'font-size\s*:\s*[^;}]+',
    caseSensitive: false,
  );

  /// 帖子富文本经常写死 `<font size="1">` 或 `style="font-size:10px"`，
  /// 这些字号会覆盖 flutter_html 的 body 样式，使「正文字号」设置对小字失效。
  /// 只剥离字号声明，保留颜色、字体等其他属性，让正文继承统一设定的字号；
  /// h1/small/sub/sup 等标签的相对字号仍按比例随设定值缩放。
  @visibleForTesting
  static String stripHardcodedFontSizes(String raw) {
    final stripped = raw.replaceAllMapped(_htmlTag, (match) {
      final tag = match.group(1)!.toLowerCase();
      var attrs = match.group(2) ?? '';
      if (tag == 'font') {
        attrs = attrs.replaceAll(_fontSizeAttr, '');
      }
      attrs = attrs.replaceAllMapped(_styleAttr, (styleMatch) {
        final quote = styleMatch.group(1)!;
        final css = styleMatch.group(2) ?? '';
        final cleaned = css
            .split(';')
            .where((decl) => !_fontSizeDecl.hasMatch(decl))
            .join(';');
        return 'style=$quote$cleaned$quote';
      });
      return '<$tag$attrs>';
    });
    return stripped.replaceAllMapped(
      _styleBlock,
      (match) => match.group(0)!.replaceAll(_cssFontSizeDecl, ''),
    );
  }

  @visibleForTesting
  static String normalizeHtml(String raw) {
    final match = _discuzPostWrapper.firstMatch(raw);
    var body = match == null ? raw : (match.group(1)?.trim() ?? raw);
    body = body.replaceAll(_discuzIgnoreJsOp, '');
    return stripHardcodedFontSizes(body);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = normalizeHtml(html);
    if (data.trim().isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final configuredSize = ref.watch(siteProvider).contentFontSize;
    final baseSize = (fontSize ?? configuredSize)
        .clamp(minContentFontSize, maxContentFontSize);
    final codeSize = (baseSize - 2).clamp(minContentFontSize, maxContentFontSize);
    return Html(
      data: data,
      extensions: [
        ImageExtension(
          builder: (ctx) {
            final src = ctx.element?.attributes['src'] ?? '';
            if (!src.startsWith('http')) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text('[图片: $src]',
                    style: TextStyle(color: scheme.outline, fontSize: 12)),
              );
            }
            return GestureDetector(
              onTap: () => onImageTap?.call(src),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AnimatedImage(
                    url: src,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    placeholder: (_) => Container(
                      height: 120,
                      color: scheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    ),
                    errorBuilder: (_, _) => Container(
                      height: 80,
                      color: scheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: Icon(Icons.broken_image_outlined, color: scheme.outline),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
      style: {
        'body': Style(
          margin: Margins.zero,
          padding: HtmlPaddings.zero,
          fontSize: FontSize(baseSize),
          lineHeight: LineHeight(1.6),
          color: scheme.onSurface,
        ),
        'p': Style(margin: Margins.only(bottom: 8)),
        'img': Style(
          width: Width(100, Unit.percent),
          height: Height.auto(),
          margin: Margins.symmetric(vertical: 6),
        ),
        'a': Style(color: scheme.primary, textDecoration: TextDecoration.none),
        'blockquote': Style(
          backgroundColor: scheme.surfaceContainerHighest,
          padding: HtmlPaddings.all(10),
          margin: Margins.symmetric(vertical: 6),
          border: Border(left: BorderSide(color: scheme.primary, width: 3)),
        ),
        'pre': Style(
          backgroundColor: scheme.surfaceContainerHighest,
          padding: HtmlPaddings.all(10),
          fontSize: FontSize(codeSize),
        ),
        'code': Style(fontSize: FontSize(codeSize)),
      },
      onLinkTap: (url, _, _) {
        if (url != null && url.startsWith('http')) {
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        }
      },
    );
  }
}

class ThreadTile extends StatelessWidget {
  const ThreadTile({super.key, required this.thread, this.onTap});

  final ThreadRow thread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      onTap: onTap ?? () => context.push('/thread/${thread.tid}'),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (thread.pinned)
            _Tag(label: '置顶', color: scheme.errorContainer, text: scheme.onErrorContainer),
          if (thread.essence)
            _Tag(label: '精', color: scheme.tertiaryContainer, text: scheme.onTertiaryContainer),
          if (thread.typeName.isNotEmpty && !thread.pinned)
            _Tag(label: thread.typeName, color: scheme.primaryContainer, text: scheme.onPrimaryContainer),
          if (thread.isNew)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Icon(Icons.fiber_new_rounded, size: 15, color: scheme.primary),
            ),
          Expanded(
            child: Text(
              thread.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: thread.pinned ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${thread.author} · ${formatTime(thread.lastpost ?? thread.dateline)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chat_bubble_outline_rounded, size: 13, color: scheme.outline),
            const SizedBox(width: 3),
            Text(formatCount(thread.replies),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const SizedBox(width: 10),
            Icon(Icons.visibility_outlined, size: 14, color: scheme.outline),
            const SizedBox(width: 3),
            Text(formatCount(thread.views),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color, required this.text});

  final String label;
  final Color color;
  final Color text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 5),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(label,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: text)),
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing, this.onTap});

  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(title,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
            ? trailing,
            TextButton(onPressed: onTap, child: const Text('更多')),
          ],
        ),
      );
}
