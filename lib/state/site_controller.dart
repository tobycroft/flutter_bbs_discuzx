import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/format.dart';
import '../core/utils.dart';
import '../data/models.dart';
import '../data/repositories.dart';

const _themeKey = 'bbs_theme_mode';
const _contentFontSizeKey = 'bbs_content_font_size';
const _oledKey = 'bbs_oled_optimized';

/// 解析首帧缓存中的 OLED 开关，兼容 bool / String 形式。
bool oledOptimizedFromRaw(Object? raw) => raw is bool
    ? raw
    : raw is String
        ? raw == 'true'
        : false;

const double defaultContentFontSize = 15;
const double minContentFontSize = 12;
const double maxContentFontSize = 26;

/// 解析并限定正文字号，兼容 SharedPreferences 中旧的 int / String 值。
double? contentFontSizeFromRaw(Object? raw) {
  final value = raw is num
      ? raw.toDouble()
      : raw is String
          ? double.tryParse(raw)
          : null;
  if (value == null || !value.isFinite) return null;
  return value.clamp(minContentFontSize, maxContentFontSize);
}

class SiteState {
  final SiteInfo info;
  final ThemeMode themeMode;
  final double contentFontSize;
  final bool oledOptimized;
  final int unreadNotify;
  final int notificationVersion;

  const SiteState({
    this.info = const SiteInfo(),
    this.themeMode = ThemeMode.system,
    this.contentFontSize = defaultContentFontSize,
    this.oledOptimized = false,
    this.unreadNotify = 0,
    this.notificationVersion = 0,
  });

  SiteState copyWith({
    SiteInfo? info,
    ThemeMode? themeMode,
    double? contentFontSize,
    bool? oledOptimized,
    int? unreadNotify,
    int? notificationVersion,
  }) =>
      SiteState(
        info: info ?? this.info,
        themeMode: themeMode ?? this.themeMode,
        contentFontSize: contentFontSize ?? this.contentFontSize,
        oledOptimized: oledOptimized ?? this.oledOptimized,
        unreadNotify: unreadNotify ?? this.unreadNotify,
        notificationVersion: notificationVersion ?? this.notificationVersion,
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
    final cachedFontSize = Utils.instance.readMeta(
      'content_font_size',
      contentFontSizeFromRaw,
    );
    final cachedOled = Utils.instance.readMeta(
      'oled_optimized',
      oledOptimizedFromRaw,
    );
    Future.microtask(() async {
      await _loadPreferences();
      if (!ref.mounted) return;
      await Future.wait([loadSite(), refreshUnread()]);
    });
    return SiteState(
      info: cachedSite ?? const SiteInfo(),
      themeMode: themeFromRaw(cachedTheme),
      contentFontSize: cachedFontSize ?? defaultContentFontSize,
      oledOptimized: cachedOled ?? false,
    );
  }

  static ThemeMode themeFromRaw(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawTheme = prefs.getString(_themeKey) ?? 'system';
      final rawSize = prefs.getDouble(_contentFontSizeKey) ??
          contentFontSizeFromRaw(prefs.getString(_contentFontSizeKey));
      final rawOled = prefs.getBool(_oledKey) ?? false;
      if (!ref.mounted) return;
      // 先恢复状态，不等待缓存写入；避免磁盘或平台通道延迟影响字号与 OLED 生效。
      state = state.copyWith(
        themeMode: themeFromRaw(rawTheme),
        contentFontSize: rawSize ?? state.contentFontSize,
        oledOptimized: rawOled,
      );
      await Utils.instance.writeMeta('theme_mode', rawTheme);
      await Utils.instance.writeMeta('oled_optimized', rawOled);
      if (rawSize != null) {
        await Utils.instance.writeMeta('content_font_size', rawSize);
      }
    } catch (_) {
      // 默认自动模式与默认正文字号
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

  Future<void> setContentFontSize(double size) async {
    final clamped = contentFontSizeFromRaw(size) ?? defaultContentFontSize;
    state = state.copyWith(contentFontSize: clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_contentFontSizeKey, clamped);
    } catch (_) {
      // 忽略持久化失败
    }
    // meta 仅用于首帧缓存，不阻塞字号持久化与界面刷新（内部已吞掉异常）。
    unawaited(Utils.instance.writeMeta('content_font_size', clamped));
  }

  /// OLED 优化：开启时自动切到暗黑模式，让纯黑配色立即生效；
  /// 关闭时保留当前显示模式，避免把用户原有的外观选择改掉。
  Future<void> setOledOptimized(bool enabled) async {
    final nextTheme = enabled ? ThemeMode.dark : state.themeMode;
    state = state.copyWith(oledOptimized: enabled, themeMode: nextTheme);
    unawaited(Utils.instance.writeMeta('oled_optimized', enabled));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_oledKey, enabled);
      if (enabled) {
        await prefs.setString(_themeKey, 'dark');
        await Utils.instance.writeMeta('theme_mode', 'dark');
      }
    } catch (_) {
      // 忽略持久化失败
    }
  }

  Future<void> loadSite() async {
    try {
      final info = await _repo.site();
      if (!ref.mounted) return;
      state = state.copyWith(info: info);
    } catch (_) {
      // 保留默认站点名
    }
  }

  Future<void> refreshUnread() async {
    try {
      final count = await _repo.notifyUnread();
      if (!ref.mounted) return;
      state = state.copyWith(unreadNotify: count);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(unreadNotify: 0);
    }
  }

  /// 处理 SSE 推送的 ready / unread / notification 事件。
  void onNotificationEvent(String event, Map<String, dynamic> data) {
    if (event == 'ready' || event == 'unread') {
      state = state.copyWith(unreadNotify: asInt(data['count']));
    } else if (event == 'notification') {
      state = state.copyWith(
        unreadNotify: asInt(data['unread'], state.unreadNotify + 1),
        notificationVersion: state.notificationVersion + 1,
      );
    }
  }
}
