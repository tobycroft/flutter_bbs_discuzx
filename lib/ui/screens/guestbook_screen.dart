import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../widgets/common.dart';
import 'login_screen.dart';

class GuestbookScreen extends ConsumerStatefulWidget {
  const GuestbookScreen({super.key});

  @override
  ConsumerState<GuestbookScreen> createState() => _GuestbookScreenState();
}

class _GuestbookScreenState extends ConsumerState<GuestbookScreen> {
  late final AppRepository _repo;
  final _contact = TextEditingController();
  final _content = TextEditingController();
  final _captcha = TextEditingController();
  CaptchaData _captchaData = const CaptchaData();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _loadCaptcha();
  }

  @override
  void dispose() {
    _contact.dispose();
    _content.dispose();
    _captcha.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    try {
      final data = await _repo.captcha();
      if (mounted) setState(() => _captchaData = data);
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (_content.text.trim().isEmpty || _captcha.text.trim().isEmpty) {
      showToast(context, '请填写留言内容与验证码', error: true);
      return;
    }
    setState(() => _sending = true);
    try {
      await _repo.guestbookSubmit(
        contact: _contact.text.trim(),
        content: _content.text.trim(),
        captchaId: _captchaData.id,
        captchaCode: _captcha.text.trim(),
      );
      if (mounted) {
        showToast(context, '留言已提交');
        _content.clear();
        _captcha.clear();
      }
    } catch (e) {
      if (mounted) showToast(context, '$e', error: true);
    } finally {
      await _loadCaptcha();
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('站长留言板')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('给站长留言',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            TextField(
              controller: _contact,
              decoration: const InputDecoration(labelText: '联系方式（选填）'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _content,
              minLines: 5,
              maxLines: 12,
              decoration: const InputDecoration(
                labelText: '留言内容',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _captcha,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '验证码',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                CaptchaImage(
                  image: _captchaData.image,
                  onTap: _loadCaptcha,
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _sending ? null : _submit,
              child: Text(_sending ? '提交中…' : '提交留言'),
            ),
          ],
        ),
      );
}
