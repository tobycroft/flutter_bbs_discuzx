import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils.dart';
import '../data/models.dart';
import '../data/repositories.dart';

const _themeKey = 'bbs_theme_mode';

class SiteState {
  final SiteInfo info;
  final ThemeMode themeMode;
  final int unreadNotify;

  const SiteState({
    this.info = const SiteInfo(),
    this.themeMode = ThemeMode.system,
    this.unreadNotify = 0,
  });

  SiteState copyWith({
    SiteInfo? info,
    ThemeMode? themeMode,
    int? unreadNotify,
  }) =>
      SiteState(
        info: info ?? this.info,
        themeMode: themeMode ?? this.themeMode,
        unreadNotify: unreadNotify ?? this.unreadNotify,
      );
}

final siteProvider = NotifierProvider<SiteNotifier, SiteState>(SiteNotifier.new);

class SiteNotifier extends Notifier<SiteState> {
  late final AppRepository _repo;

  @override
  SiteState build() {
    _repo = ref.watch(repositoryProvider);
    final cachedSite = AppRepository.cachedSite();
    final cachedTheme = Utils.instance.readMeta('theme_mode', (raw) => '$raw');
    Future.microtask(() async {
      await _loadTheme();
      await Future.wait([loadSite(), refreshUnread()]);
    });
    return SiteState(
      info: cachedSite ?? const SiteInfo(),
      themeMode: themeFromRaw(cachedTheme),
    );
  }

  static ThemeMode themeFromRaw(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> _loadTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_themeKey) ?? 'system';
      await Utils.instance.writeMeta('theme_mode', raw);
      state = state.copyWith(themeMode: themeFromRaw(raw));
    } catch (_) {
      // 默认自动模式（跟随系统）
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final raw = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await Utils.instance.writeMeta('theme_mode', raw);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, raw);
    } catch (_) {
      // 忽略持久化失败
    }
  }

  Future<void> loadSite() async {
    try {
      state = state.copyWith(info: await _repo.site());
    } catch (_) {
      // 保留默认站点名
    }
  }

  Future<void> refreshUnread() async {
    try {
      state = state.copyWith(unreadNotify: await _repo.notifyUnread());
    } catch (_) {
      state = state.copyWith(unreadNotify: 0);
    }
  }
}
