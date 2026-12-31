import 'dart:convert';

/// 自动更新清单（对应 workflow 发布到 Release 的 version.json）。
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.tag,
    required this.apkUrl,
    this.apkSha256 = '',
    this.apkSize = 0,
    this.mandatory = false,
    this.minSupported = 1,
    this.notes = '',
    this.publishedAt = '',
    this.channel = '',
  });

  final int versionCode;
  final String versionName;
  final String tag;
  final String apkUrl;
  final String apkSha256;
  final int apkSize;
  final bool mandatory;
  final int minSupported;
  final String notes;
  final String publishedAt;
  final String channel;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) => AppUpdateInfo(
        versionCode: _asInt(json['version_code']),
        versionName: '${json['version_name'] ?? ''}',
        tag: '${json['tag'] ?? ''}',
        apkUrl: '${json['apk_url'] ?? ''}',
        apkSha256: '${json['apk_sha256'] ?? ''}',
        apkSize: _asInt(json['apk_size']),
        mandatory: json['mandatory'] == true,
        minSupported: _asInt(json['min_supported'], fallback: 1),
        notes: '${json['notes'] ?? ''}',
        publishedAt: '${json['published_at'] ?? ''}',
        channel: '${json['channel'] ?? ''}',
      );

  static AppUpdateInfo parse(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('version.json 根节点不是对象');
    }
    return AppUpdateInfo.fromJson(decoded);
  }

  static int _asInt(Object? value, {int fallback = 0}) =>
      value is int ? value : int.tryParse('${value ?? ''}') ?? fallback;

  String get displayVersion =>
      versionName.isNotEmpty ? 'v$versionName ($tag)' : tag;
}

/// 是否应当提示更新：远端 code 更高，且未被用户跳过当前版本。
bool shouldPromptUpdate({
  required AppUpdateInfo remote,
  required int currentCode,
  int? skippedCode,
  bool ignoreSkip = false,
  String channel = '',
}) {
  // 渠道不匹配时不跨渠道提示更新（空 channel 兼容旧清单）。
  if (channel.isNotEmpty && remote.channel.isNotEmpty && remote.channel != channel) {
    return false;
  }
  if (remote.versionCode <= currentCode) return false;
  if (remote.apkUrl.isEmpty) return false;
  if (!ignoreSkip && skippedCode != null && skippedCode >= remote.versionCode) {
    return false;
  }
  return true;
}

/// 是否强制更新：低于最低支持版本，或清单显式标记强制。
bool isMandatoryUpdate(AppUpdateInfo remote, int currentCode) =>
    remote.mandatory || currentCode < remote.minSupported;
