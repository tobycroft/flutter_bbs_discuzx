import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const searchHistoryKey = 'bbs_search_history';
const maxSearchHistory = 12;

final searchHistoryProvider = Provider<SearchHistoryStore>(
  (ref) => SearchHistoryStore(),
);

/// 搜索页本地历史：最新的在前，去重并限制条数。
class SearchHistoryStore {
  Future<List<String>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _sanitize(prefs.getStringList(searchHistoryKey) ?? const []);
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> record(String keyword) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return load();
    final next = [kw, ...(await load()).where((e) => e != kw)]
        .take(maxSearchHistory)
        .toList();
    await _save(next);
    return next;
  }

  Future<List<String>> remove(String keyword) async {
    final next = (await load()).where((e) => e != keyword).toList();
    await _save(next);
    return next;
  }

  Future<List<String>> clear() async {
    await _save(const []);
    return const [];
  }

  Future<void> _save(List<String> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(searchHistoryKey, items);
    } catch (_) {
      // 忽略持久化失败，历史仅作本地辅助。
    }
  }

  List<String> _sanitize(List<String> raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final item in raw) {
      final kw = item.trim();
      if (kw.isNotEmpty && seen.add(kw)) out.add(kw);
      if (out.length >= maxSearchHistory) break;
    }
    return out;
  }
}
