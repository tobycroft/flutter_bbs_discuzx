import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../core/app_update.dart';
import '../core/proxy_manager.dart';

const _lastPromptKey = 'bbs_update_last_prompt_ms';
const _skippedCodeKey = 'bbs_update_skipped_code';
const _autoCheckInterval = Duration(hours: 6);

enum UpdateStatus {
  idle,
  checking,
  available,
  downloading,
  installing,
  done,
  error,
}

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.info,
    this.progress = 0,
    this.error = '',
    this.showDialog = false,
    this.currentVersion = '',
    this.currentCode = 0,
  });

  final UpdateStatus status;
  final AppUpdateInfo? info;
  final double progress;
  final String error;
  final bool showDialog;
  final String currentVersion;
  final int currentCode;

  bool get busy => status == UpdateStatus.checking ||
      status == UpdateStatus.downloading ||
      status == UpdateStatus.installing;

  UpdateState copyWith({
    UpdateStatus? status,
    AppUpdateInfo? info,
    double? progress,
    String? error,
    bool? showDialog,
    String? currentVersion,
    int? currentCode,
    bool clearInfo = false,
    bool clearError = false,
  }) =>
      UpdateState(
        status: status ?? this.status,
        info: clearInfo ? null : (info ?? this.info),
        progress: progress ?? this.progress,
        error: clearError ? '' : (error ?? this.error),
        showDialog: showDialog ?? this.showDialog,
        currentVersion: currentVersion ?? this.currentVersion,
        currentCode: currentCode ?? this.currentCode,
      );
}

final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(
  UpdateNotifier.new,
);

/// 应用自动更新：按发布渠道从对应 GitHub Release 的 version.json 检查版本，
/// 下载 APK 并校验 SHA256 后调起系统安装器。
class UpdateNotifier extends Notifier<UpdateState> {
  UpdateNotifier() {
    _dio.httpClientAdapter = _buildAdapter();
    ProxyManager.instance.addListener((_) {
      final current = _dio.httpClientAdapter;
      if (current is IOHttpClientAdapter) {
        _dio.httpClientAdapter = _buildAdapter();
        current.close();
      }
    });
  }

  final Dio _dio = Dio(BaseOptions(
    followRedirects: true,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 60),
    sendTimeout: const Duration(seconds: 15),
  ));

  static IOHttpClientAdapter _buildAdapter() =>
      IOHttpClientAdapter(
        createHttpClient: () => ProxyManager.instance.createHttpClient(),
      );

  @override
  UpdateState build() {
    Future.microtask(_loadCurrentVersion);
    return const UpdateState();
  }

  Future<int> _loadCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final code = int.tryParse(info.buildNumber) ?? 0;
      state = state.copyWith(
        currentVersion: 'v${info.version} (${info.buildNumber})',
        currentCode: code,
      );
      return code;
    } catch (_) {
      return 0;
    }
  }

  /// 启动后延迟检查，避免影响首屏加载；6 小时内不重复自动弹窗。
  Future<void> scheduleAutoCheck() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!state.busy) await check(manual: false);
  }

  Future<void> check({required bool manual}) async {
    if (state.busy) return;
    state = state.copyWith(
      status: UpdateStatus.checking,
      clearError: true,
      showDialog: false,
    );
    try {
      final currentCode = await _loadCurrentVersion();
      final prefs = await SharedPreferences.getInstance();
      final skippedCode = prefs.getInt(_skippedCodeKey);
      final lastPrompt = prefs.getInt(_lastPromptKey) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;

      final response = await _dio.get<String>(
        ApiConfig.updateManifestUrl,
        queryParameters: {'_t': DateTime.now().millisecondsSinceEpoch},
      );
      final remote = AppUpdateInfo.parse('${response.data}');
      final hasUpdate = shouldPromptUpdate(
        remote: remote,
        currentCode: currentCode,
        skippedCode: skippedCode,
        ignoreSkip: manual,
        channel: ApiConfig.releaseChannel,
      );
      if (!hasUpdate) {
        state = state.copyWith(
          status: UpdateStatus.idle,
          info: remote,
          clearInfo: remote.versionCode <= currentCode,
          showDialog: false,
        );
        if (manual) return;
        return;
      }

      // 非强制更新时，6 小时内不重复自动打扰。
      final mandatory = isMandatoryUpdate(remote, currentCode);
      final cooledDown = manual ||
          mandatory ||
          now - lastPrompt >= _autoCheckInterval.inMilliseconds;
      if (!cooledDown) {
        state = state.copyWith(status: UpdateStatus.idle, info: remote);
        return;
      }

      await prefs.setInt(_lastPromptKey, now);
      state = state.copyWith(
        status: UpdateStatus.available,
        info: remote,
        progress: 0,
        showDialog: true,
      );
    } catch (e) {
      state = state.copyWith(
        status: manual ? UpdateStatus.error : UpdateStatus.idle,
        showDialog: manual,
        error: '检查更新失败：${_friendlyError(e)}',
      );
    }
  }

  Future<void> dismiss() async {
    state = state.copyWith(showDialog: false);
  }

  Future<void> skipThisVersion() async {
    final remote = state.info;
    if (remote != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_skippedCodeKey, remote.versionCode);
    }
    state = state.copyWith(showDialog: false, status: UpdateStatus.idle);
  }

  Future<void> downloadAndInstall() async {
    final remote = state.info;
    if (remote == null || remote.apkUrl.isEmpty) return;
    if (remote.channel.isNotEmpty && remote.channel != ApiConfig.releaseChannel) {
      return;
    }
    if (!Platform.isAndroid) {
      state = state.copyWith(
        showDialog: false,
        status: UpdateStatus.idle,
        error: 'Android 以外的平台请通过应用商店更新',
      );
      return;
    }

    state = state.copyWith(
      status: UpdateStatus.downloading,
      progress: 0,
      showDialog: true,
      clearError: true,
    );
    try {
      final dir = await getApplicationSupportDirectory();
      final updateDir = Directory('${dir.path}/update');
      if (!updateDir.existsSync()) updateDir.createSync(recursive: true);
      final target = File('${updateDir.path}/bbs_discuzx-${remote.tag}.apk');
      // 已完整下载过的同版本包直接复用（如用户开启未知应用权限后重试）。
      bool validCached = false;
      if (target.existsSync() && remote.apkSha256.isNotEmpty) {
        final digest = sha256.convert(await target.readAsBytes()).toString();
        validCached =
            digest.toLowerCase() == remote.apkSha256.toLowerCase();
      }
      if (!validCached) {
        if (target.existsSync()) target.deleteSync();
        await _dio.download(
          remote.apkUrl,
          target.path,
          onReceiveProgress: (received, total) {
            if (total > 0) {
              state = state.copyWith(
                status: UpdateStatus.downloading,
                progress: received / total,
              );
            }
          },
        );
      }

      if (remote.apkSha256.isNotEmpty) {
        final digest = sha256.convert(await target.readAsBytes()).toString();
        if (digest.toLowerCase() != remote.apkSha256.toLowerCase()) {
          target.deleteSync();
          throw const FormatException('安装包校验失败，请稍后重试');
        }
      }

      state = state.copyWith(
        status: UpdateStatus.installing,
        progress: 1,
        showDialog: true,
      );
      const installer = MethodChannel('bbs_discuzx/installer');
      final allowed = await installer.invokeMethod<bool>('canInstall') ?? false;
      if (!allowed) {
        await installer.invokeMethod<void>('openInstallSettings');
        throw Exception('请开启「安装未知应用」权限后再次点击更新');
      }
      final ok = await installer.invokeMethod<bool>(
            'installApk',
            {'path': target.path},
          ) ??
          false;
      if (!ok) {
        throw Exception('调起安装器失败，请允许安装未知应用后重试');
      }
      state = state.copyWith(
        status: UpdateStatus.done,
        showDialog: false,
      );
    } catch (e) {
      state = state.copyWith(
        status: UpdateStatus.error,
        showDialog: true,
        error: _friendlyError(e),
      );
    }
  }

  String _friendlyError(Object e) {
    final text = e.toString().replaceFirst('Exception: ', '');
    if (text.contains('FormatException')) return '安装包校验失败，请稍后重试';
    if (text.contains('SocketException') || text.contains('TimeoutException')) {
      return '网络异常，请稍后重试';
    }
    return text.length > 120 ? text.substring(0, 120) : text;
  }
}
