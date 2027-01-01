import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../widgets/common.dart';

class PostThreadScreen extends ConsumerStatefulWidget {
  const PostThreadScreen({super.key, this.initialFid = 0});

  final int initialFid;

  @override
  ConsumerState<PostThreadScreen> createState() => _PostThreadScreenState();
}

class _PostThreadScreenState extends ConsumerState<PostThreadScreen> {
  late final AppRepository _repo;
  final _title = TextEditingController();
  final _content = TextEditingController();
  List<ForumGroup> _groups = [];
  int? _fid;
  int _typeid = 0;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(repositoryProvider);
    _fid = widget.initialFid > 0 ? widget.initialFid : null;
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final groups = await _repo.tree();
      if (!mounted) return;
      final options = <Forum>[];
      for (final g in groups) {
        for (final f in g.forums) {
          if (!f.isContainer && f.canPost) options.add(f);
          options.addAll(f.subforums.where((s) => !s.isContainer && s.canPost));
        }
      }
      setState(() => _groups = groups);
      if (_fid == null && options.isNotEmpty) {
        setState(() => _fid = options.first.fid);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  List<Forum> _postableForums() {
    final out = <Forum>[];
    for (final g in _groups) {
      for (final f in g.forums) {
        if (!f.isContainer && f.canPost) out.add(f);
        out.addAll(f.subforums.where((s) => !s.isContainer && s.canPost));
      }
    }
    return out;
  }

  Future<void> _submit() async {
    final fid = _fid;
    if (fid == null) {
      showToast(context, '请选择可发帖的版块', error: true);
      return;
    }
    if (_title.text.trim().isEmpty || _content.text.trim().isEmpty) {
      showToast(context, '请填写标题与正文', error: true);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final res = await _repo.createThread(
        fid: fid,
        title: _title.text.trim(),
        content: _content.text.trim(),
        typeid: _typeid,
      );
      if (!mounted) return;
      final tid = asInt(res['tid'] ?? res['id']);
      showToast(context, '发布成功');
      if (tid > 0) {
        // 替换发帖页而非重置整栈，返回键回到原来的版块页。
        context.replace('/thread/$tid');
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final forums = _postableForums();
    final selected = forums.where((f) => f.fid == _fid).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('发布主题')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<int>(
            initialValue: _fid,
            decoration: const InputDecoration(labelText: '选择版块'),
            items: forums
                .map((f) => DropdownMenuItem(value: f.fid, child: Text(f.name)))
                .toList(),
            onChanged: (v) => setState(() {
              _fid = v;
              _typeid = 0;
            }),
          ),
          if (selected != null && selected.types.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ChoiceChip(
                      label: const Text('无分类'),
                      selected: _typeid == 0,
                      onSelected: (_) => setState(() => _typeid = 0)),
                  const SizedBox(width: 8),
                  ...selected.types.map((t) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(t.name),
                          selected: _typeid == t.id,
                          onSelected: (_) => setState(() => _typeid = t.id),
                        ),
                      )),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: '标题'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _content,
            minLines: 8,
            maxLines: 20,
            decoration: const InputDecoration(
              labelText: '正文',
              alignLabelWithHint: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? '发布中…' : '发布'),
          ),
        ],
      ),
    );
  }
}
