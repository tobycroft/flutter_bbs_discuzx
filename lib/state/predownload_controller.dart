import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils.dart';

const String preDownloadSettingsPrefsKey = 'bbs_predownload_settings';
const String preDownloadSettingsMetaKey = 'predownload_settings';
const int minPreDownloadThreads = 1;
const int maxPreDownloadThreads = 16;
const int defaultPreDownloadThreads = 1;

/// 预下载设置：主开关控制总开关，细节页可分别控制帖子正文与图片，以及并发线程数。
///
/// 联动约束：图片预下载依赖帖子预下载（imageEnabled => threadEnabled）。
class PreDownloadState {
  const PreDownloadState({
    this.enabled = false,
    this.threadEnabled = true,
    this.imageEnabled = false,
    this.concurrency = defaultPreDownloadThreads,
    this.restored = false,
  });

  final bool enabled;
  final bool threadEnabled;
  final bool imageEnabled;
  final int concurrency;

  /// 是否已从 SharedPreferences 完成持久化设置恢复。
  /// 为 false 时不能启动预下载，避免登录态恢复前以游客身份写入错误缓存域。
  final bool restored;

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'thread_enabled': threadEnabled,
        'image_enabled': imageEnabled,
        'concurrency': concurrency,
      };

  factory PreDownloadState.fromRaw(Object? raw, {bool restored = true}) {
    Object? decoded = raw;
    if (raw is String) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return PreDownloadState(restored: restored);
      }
    }
    if (decoded is! Map) return PreDownloadState(restored: restored);
    final map = decoded;
    bool flag(Object? v, bool fallback) => switch (v) {
          bool b => b,
          num n => n != 0,
          String s => s == 'true' || s == '1',
          _ => fallback,
        };
    final image = flag(map['image_enabled'], false);
    final thread = flag(map['thread_enabled'], true) || image;
    final rawThreads = map['concurrency'];
    final count = rawThreads is num
        ? rawThreads.round()
        : rawThreads is String
            ? int.tryParse(rawThreads)
            : null;
    return PreDownloadState(
      enabled: flag(map['enabled'], false),
      threadEnabled: thread,
      imageEnabled: image,
      concurrency: (count ?? defaultPreDownloadThreads)
          .clamp(minPreDownloadThreads, maxPreDownloadThreads),
      restored: restored,
    );
  }

  /// 一级主开关：打开时所有预下载功能全部启用；关闭时保留细节配置。
  PreDownloadState withMaster(bool value) => value
      ? copyWith(enabled: true, threadEnabled: true, imageEnabled: true)
      : copyWith(enabled: false);

  /// 二级细节开关联动：打开图片自动打开帖子，关闭帖子连带关闭图片。
  PreDownloadState withDetails({
    bool? thread,
    bool? image,
    int? concurrency,
  }) {
    final nextThread = image == true ? true : (thread ?? threadEnabled);
    final nextImage = thread == false ? false : (image ?? imageEnabled);
    final nextConcurrency = (concurrency ?? this.concurrency)
        .clamp(minPreDownloadThreads, maxPreDownloadThreads);
    return copyWith(
      threadEnabled: nextThread,
      imageEnabled: nextImage,
      concurrency: nextConcurrency,
    );
  }

  PreDownloadState copyWith({
    bool? enabled,
    bool? threadEnabled,
    bool? imageEnabled,
    int? concurrency,
    bool? restored,
  }) =>
      PreDownloadState(
        enabled: enabled ?? this.enabled,
        threadEnabled: threadEnabled ?? this.threadEnabled,
        imageEnabled: imageEnabled ?? this.imageEnabled,
        concurrency: concurrency ?? this.concurrency,
        restored: restored ?? this.restored,
      );
}

final preDownloadProvider =
    NotifierProvider<PreDownloadNotifier, PreDownloadState>(
  PreDownloadNotifier.new,
);

class PreDownloadNotifier extends Notifier<PreDownloadState> {
  @override
  PreDownloadState build() {
    final cached = Utils.instance.readMeta<Map<String, dynamic>>(
      preDownloadSettingsMetaKey,
      (raw) =>
          raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
    Future.microtask(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(preDownloadSettingsPrefsKey);
        if (!ref.mounted) return;
        final restored = PreDownloadState.fromRaw(raw);
        state = restored;
        await Utils.instance.writeMeta(
            preDownloadSettingsMetaKey, restored.toJson());
      } catch (_) {
        // 设置读取失败时保持默认值。
      }
    });
    // 首帧先用 meta 缓存展示开关状态，但尚未完成持久化恢复，
    // 引擎必须等 restored == true 后再启动，避免用错误的账号域写缓存。
    return cached == null
        ? const PreDownloadState()
        : PreDownloadState.fromRaw(cached, restored: false);
  }

  Future<void> setEnabled(bool value) => _persist(state.withMaster(value));

  Future<void> setThreadEnabled(bool value) =>
      _persist(state.withDetails(thread: value));

  Future<void> setImageEnabled(bool value) =>
      _persist(state.withDetails(image: value));

  /// 拖动过程中只更新内存，松手时再落盘。
  Future<void> setConcurrency(int value, {bool persist = true}) {
    final next = state.withDetails(concurrency: value);
    state = next;
    if (!persist) return Future.value();
    return _persist(next);
  }

  Future<void> _persist(PreDownloadState next) async {
    state = next;
    unawaited(Utils.instance.writeMeta(
        preDownloadSettingsMetaKey, next.toJson()));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          preDownloadSettingsPrefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // 忽略持久化失败。
    }
  }
}
