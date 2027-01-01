import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/site_controller.dart';
import 'common.dart';

const _previewHtml = '这是帖子里的普通正文文字。'
    '<br/><font size="1">这是原本极小的富文本字号（size=1）</font>'
    '<br/><span style="font-size: 10px; color: #888;">这是内联 10px 小字</span>';

/// “我的”页的正文字号入口：点击进入滑块设置，并实时预览富文本小字效果。
class ContentFontSizeTile extends ConsumerWidget {
  const ContentFontSizeTile({super.key, this.contentPadding});

  /// 嵌在个人卡片内时传 EdgeInsets.zero，与卡片内其他 ListTile 对齐。
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(siteProvider).contentFontSize;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: contentPadding,
      leading: Icon(Icons.text_fields_rounded, color: scheme.primary),
      title: const Text('正文字号'),
      subtitle: Text(
        '${size.round()}${size == defaultContentFontSize ? '（默认）' : ''} · 帖子正文（含富文本）',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Aa', style: TextStyle(fontWeight: FontWeight.w600, fontSize: size)),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => const ContentFontSizeDialog(),
      ),
    );
  }
}

class ContentFontSizeDialog extends ConsumerStatefulWidget {
  const ContentFontSizeDialog({super.key});

  @override
  ConsumerState<ContentFontSizeDialog> createState() =>
      _ContentFontSizeDialogState();
}

class _ContentFontSizeDialogState
    extends ConsumerState<ContentFontSizeDialog> {
  late double _draft;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(siteProvider).contentFontSize;
  }

  Future<void> _apply(double value) async {
    await ref.read(siteProvider.notifier).setContentFontSize(value);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rounded = _draft.round();
    return AlertDialog(
      title: const Text('正文字号'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('调整帖子正文（含富文本）的显示字号，实时生效',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          Row(
            children: [
              const Text('小', style: TextStyle(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: _draft,
                  min: minContentFontSize,
                  max: maxContentFontSize,
                  divisions: (maxContentFontSize - minContentFontSize).round(),
                  label: '$rounded',
                  onChanged: (value) => setState(() => _draft = value),
                ),
              ),
              const Text('大', style: TextStyle(fontSize: 12)),
            ],
          ),
          Row(
            children: [
              Text('当前：$rounded（默认 ${defaultContentFontSize.round()}）',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              const Spacer(),
              TextButton(
                onPressed: () => setState(() => _draft = defaultContentFontSize),
                child: const Text('恢复默认'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: RichHtml(html: _previewHtml, fontSize: _draft),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => _apply(_draft),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
