import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地收藏的版块入口，仅保存在 Flutter 前端 SharedPreferences，不依赖后端。
class FavoriteForum {
  final int fid;
  final String name;
  final String? groupName;
  final bool hasSubforums;

  const FavoriteForum({
    required this.fid,
    required this.name,
    this.groupName,
    this.hasSubforums = false,
  });

  factory FavoriteForum.fromJson(dynamic v) {
    final m = v is String
        ? (jsonDecode(v) as Map<String, dynamic>)
        : (v as Map<String, dynamic>);
    return FavoriteForum(
      fid: (m['fid'] as num?)?.toInt() ?? 0,
      name: (m['name'] as String?) ?? '',
      groupName: m['group_name'] as String?,
      hasSubforums: (m['has_subforums'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'fid': fid,
        'name': name,
        'group_name': groupName,
        'has_subforums': hasSubforums,
      };
}

final favoriteForumsProvider =
    NotifierProvider<FavoriteForumsNotifier, List<FavoriteForum>>(
  FavoriteForumsNotifier.new,
);

class FavoriteForumsNotifier extends Notifier<List<FavoriteForum>> {
  static const String storageKey = 'bbs_favorite_forums';

  @override
  List<FavoriteForum> build() {
    Future.microtask(_load);
    return const [];
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(storageKey) ?? const <String>[];
      state = raw
          .map((s) {
            try {
              return FavoriteForum.fromJson(s);
            } catch (_) {
              return null;
            }
          })
          .whereType<FavoriteForum>()
          .where((e) => e.fid > 0 && e.name.isNotEmpty)
          .toList();
    } catch (_) {
      // 读取失败时保持空列表
    }
  }

  Future<void> _persist(List<FavoriteForum> next) async {
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        storageKey,
        next.map((e) => jsonEncode(e.toJson())).toList(),
      );
    } catch (_) {
      // 忽略持久化失败
    }
  }

  bool contains(int fid) => state.any((e) => e.fid == fid);

  /// 长按切换收藏，返回切换后是否为已收藏状态。
  Future<bool> toggle(FavoriteForum forum) async {
    if (forum.fid <= 0) return false;
    if (contains(forum.fid)) {
      await remove(forum.fid);
      return false;
    }
    await _persist([...state, forum]);
    return true;
  }

  Future<void> remove(int fid) async {
    await _persist(state.where((e) => e.fid != fid).toList());
  }
}
