import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import 'proxy_manager.dart';

/// AOSS 取件码解析结果。
///
/// 后端（AossTGW/app/v3/file/delivery.go、AossGoSdk/v3_pickup.go）签发的地址形如：
///   https://image.tuuz.cc/file/{base64url(end|idOrMd5|sign)}.jpg
/// 三段含义：
///   1. end：秒级到期时间戳
///   2. idOrMd5：附件自增 id（旧版服务端签发）或 32 位文件 MD5（新版本地签发）
///   3. sign：md5(end|idOrMd5|secret)，随 end 变化的签名，【不是】文件唯一 ID
class PickupCode {
  const PickupCode({required this.end, required this.idOrMd5, required this.sign});

  final String end;
  final String idOrMd5;
  final String sign;

  String get fileId => idOrMd5.toLowerCase();
}

/// 论坛本地缓存工具。
///
/// 图片按 AOSS 取件码里的稳定文件标识（idOrMd5）落盘，不按随到期时间变化的
/// base64 临时文件名或签名缓存；落盘字节做轻量可逆混淆、存为无图片扩展名的
/// `.bbs` 文件，并在目录放置 `.nomedia`，因此是纯缓存，不会被系统相册扫描或展示。
class Utils {
  Utils._();

  static final Utils instance = Utils._();

  static final RegExp _hex32 = RegExp(r'^[0-9a-fA-F]{32}$');
  static final RegExp _digits = RegExp(r'^[0-9]{1,20}$');
  static final RegExp _safeKey = RegExp(r'^[0-9a-fA-F]{1,32}$');
  static final RegExp _safeMetaKey = RegExp(r'^[A-Za-z0-9_-]{1,120}$');
  static const int _maxImageBytes = 400 * 1024 * 1024;
  static const int _maxMetaBytes = 60 * 1024 * 1024;
  static const String _cacheTag = 'BBSC1';
  static const List<int> _obfuscationKey = [0x5A, 0xA7, 0x3C, 0xE1, 0x19, 0x8D, 0x62, 0xF4];

  /// 启动阶段只预加载首屏高频元数据；帖子详情等按访问量增长的缓存改为按需同步读盘，
  /// 避免缓存多了之后冷启动要解析所有 JSON。
  static const Set<String> _preloadKeys = {
    'site_info',
    'forum_tree',
    'banners',
    'dashboard_threads',
    'dashboard_replies',
    'dashboard_hot',
    'theme_mode',
    'content_font_size',
    'oled_optimized',
  };

  Directory? _root;
  final Map<String, dynamic> _meta = {};
  final Map<String, Future<Uint8List>> _inflight = {};
  int _downloadCount = 0;
  int _metaWriteCount = 0;

  /// 当前实际使用的缓存根目录路径，供“系统说明”页面展示。
  String get cacheRootPath => _root?.path ?? '(尚未初始化)';

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// 启动时预加载私有缓存目录与首屏元数据，保证首帧即可显示社区名称与版块。
  /// [rootOverride] 供测试指定临时缓存根目录，避免依赖平台插件。
  Future<void> init({Directory? rootOverride}) async {
    if (rootOverride != null) {
      rootOverride.createSync(recursive: true);
      _root = rootOverride;
    }
    final root = await _ensureRoot();
    final metaDir = Directory('${root.path}/meta');
    if (!metaDir.existsSync()) metaDir.createSync(recursive: true);
    for (final entity in metaDir.listSync()) {
      if (entity is File && entity.path.endsWith('.json')) {
        final key = entity.path.split(Platform.pathSeparator).last
            .replaceFirst('.json', '');
        if (!_shouldPreload(key)) continue;
        try {
          final decoded = jsonDecode(await entity.readAsString());
          // 元数据既可能是对象（站点信息、分页），也可能是数组（版块树、看板列表）。
          if (decoded is Map<String, dynamic> || decoded is List<dynamic>) {
            _meta[key] = decoded;
          }
        } catch (_) {
          // 忽略损坏的单个缓存文件。
        }
      }
    }
  }

  static bool _shouldPreload(String key) =>
      _preloadKeys.contains(key) ||
      key.startsWith('latest_threads_') ||
      key.startsWith('forum_threads_');

  static String _metaFileName(String key) =>
      _safeMetaKey.hasMatch(key)
          ? '$key.json'
          : '${md5.convert(utf8.encode(key))}.json';

  /// 缓存根目录：优先公共 Download/discuz/.cache，
  /// Android 11+ 未获得“所有文件访问权限”时回退到 APP 外部私有目录。
  Future<Directory> _ensureRoot() async {
    final cached = _root;
    if (cached != null) {
      Directory('${cached.path}/images').createSync(recursive: true);
      Directory('${cached.path}/meta').createSync(recursive: true);
      return cached;
    }
    Directory? root;
    for (final candidate in await _candidateRoots()) {
      if (_tryWritable(candidate)) {
        root = candidate;
        break;
      }
    }
    root ??= await getApplicationSupportDirectory();
    final images = Directory('${root.path}/images');
    final meta = Directory('${root.path}/meta');
    images.createSync(recursive: true);
    meta.createSync(recursive: true);
    // 阻止系统媒体库/相册扫描缓存目录。
    final nomedia = File('${root.path}/.nomedia');
    if (!nomedia.existsSync()) {
      try {
        nomedia.writeAsStringSync('');
      } catch (_) {}
    }
    return _root = root;
  }

  Future<List<Directory>> _candidateRoots() async {
    // 正式版与测试版包名/UID 不同，公共 Download 目录必须按渠道隔离，
    // 否则一方创建的 .bbs / .tmp 文件另一方无法覆盖或删除。
    final cacheDir = '.cache/${ApiConfig.releaseChannel}';
    final candidates = <Directory>[
      Directory('/sdcard/Download/discuz/$cacheDir'),
    ];
    try {
      final external = await getExternalStorageDirectory();
      if (external != null) {
        candidates.add(Directory('${external.path}/Download/discuz/$cacheDir'));
      }
    } catch (_) {}
    try {
      final support = await getApplicationSupportDirectory();
      candidates.add(Directory('${support.path}/.bbs_cache'));
    } catch (_) {}
    return candidates;
  }

  bool _tryWritable(Directory dir) {
    try {
      dir.createSync(recursive: true);
      final probe = File('${dir.path}/.write_probe');
      probe.writeAsStringSync('1');
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 清空内存中的元数据缓存（测试隔离用）。
  void clearMeta() => _meta.clear();

  /// 未在内存中的元数据按需同步读盘一次，保证帖子详情等缓存也能首帧秒显，
  /// 同时无需在启动时解析全部缓存文件。未初始化缓存根目录时直接返回 null。
  dynamic _readMetaFileSync(String key) {
    final root = _root;
    if (root == null) return null;
    final file = File('${root.path}/meta/${_metaFileName(key)}');
    if (!file.existsSync()) return null;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, dynamic> || decoded is List<dynamic>) {
        _meta[key] = decoded;
        return decoded;
      }
    } catch (_) {
      // 忽略损坏的单个缓存文件。
    }
    return null;
  }

  /// 同步读取缓存元数据（内存命中或单次同步读盘）。
  T? readMeta<T>(String key, T Function(dynamic raw) decoder) {
    final raw = _meta[key] ?? _readMetaFileSync(key);
    if (raw == null) return null;
    try {
      return decoder(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeMeta(String key, Object data) async {
    _meta[key] = data;
    try {
      final root = await _ensureRoot();
      final file = File('${root.path}/meta/${_metaFileName(key)}');
      final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsString(jsonEncode(data));
      try {
        if (file.existsSync()) await file.delete();
        await tmp.rename(file.path);
      } catch (_) {
        if (tmp.existsSync()) await tmp.delete();
      }
      if (++_metaWriteCount % 20 == 0) await _trimMeta();
    } catch (_) {
      // 缓存写入失败不影响正常浏览。
    }
  }

  /// 删除单个元数据缓存。
  Future<void> removeMeta(String key) async {
    _meta.remove(key);
    try {
      final root = await _ensureRoot();
      final file = File('${root.path}/meta/${_metaFileName(key)}');
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }

  /// 按 key 条件删除元数据缓存（用于发帖、回复、删除后的定向失效）。
  Future<void> removeMetaWhere(bool Function(String key) match) async {
    final matched = _meta.keys.where(match).toList();
    for (final key in matched) {
      _meta.remove(key);
    }
    try {
      final root = await _ensureRoot();
      final dir = Directory('${root.path}/meta');
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.endsWith('.json')) {
          final key = entity.path
              .split(Platform.pathSeparator)
              .last
              .replaceFirst('.json', '');
          if (matched.contains(key) || match(key)) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  /// 控制元数据缓存体积，淘汰最旧的非首屏缓存。
  Future<void> _trimMeta() async {
    try {
      final root = await _ensureRoot();
      final dir = Directory('${root.path}/meta');
      if (!dir.existsSync()) return;
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) =>
            a.statSync().modified.compareTo(b.statSync().modified));
      int total = files.fold(0, (sum, f) => sum + f.statSync().size);
      for (final file in files) {
        if (total <= _maxMetaBytes) break;
        final key = file.path
            .split(Platform.pathSeparator)
            .last
            .replaceFirst('.json', '');
        if (_shouldPreload(key)) continue;
        final size = file.statSync().size;
        try {
          file.deleteSync();
        } catch (_) {
          continue;
        }
        _meta.remove(key);
        total -= size;
      }
    } catch (_) {}
  }

  /// 解析 AOSS 临时取件地址，返回 end / idOrMd5 / sign 三段。
  static PickupCode? parsePickupCode(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return null;
    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (_) {
      return null;
    }
    final segments = uri.pathSegments;
    final fileIndex = segments.indexOf('file');
    String? code;
    if (fileIndex >= 0 && fileIndex + 1 < segments.length) {
      code = segments.sublist(fileIndex + 1).join('/');
    } else {
      code = uri.queryParameters['code'];
    }
    if (code == null || code.isEmpty) return null;
    // 去掉 .jpg / .png 等后缀； delivery.go 允许标准 base64 的 '+' 被转成空格。
    final dot = code.lastIndexOf('.');
    if (dot > 0 && code.length - dot <= 11) {
      code = code.substring(0, dot);
    }
    code = code.replaceAll(' ', '+');
    if (code.isEmpty || code.length > 256) return null;
    // 统一为可解码的标准 base64 并补齐 padding（兼容 RawURLEncoding / StdEncoding）。
    final normalized = code
        .replaceAll('-', '+')
        .replaceAll('_', '/')
        .padRight((code.length + 3) ~/ 4 * 4, '=');
    String payload;
    try {
      payload = utf8.decode(base64.decode(normalized));
    } catch (_) {
      return null;
    }
    final parts = payload.split('|');
    if (parts.length != 3) return null;
    if (!_digits.hasMatch(parts[0]) || !_hex32.hasMatch(parts[2])) return null;
    if (!(_hex32.hasMatch(parts[1]) || _digits.hasMatch(parts[1]))) return null;
    return PickupCode(end: parts[0], idOrMd5: parts[1].toLowerCase(), sign: parts[2].toLowerCase());
  }

  /// 从 AOSS 临时取件地址解析稳定的文件唯一 ID（第二段 idOrMd5）。
  ///
  /// 第三段是随 end 变化的签名，不能作为缓存键；base64 文件名本身也会随到期时间变化。
  static String? extractFileId(String raw) => parsePickupCode(raw)?.fileId;

  /// 计算图片的本地存储键：优先用 AOSS 唯一 ID，兼容永久 /attachment 地址，
  /// 其余图片退化为完整 URL 的 MD5，同样不依赖临时文件名与签名。
  static String cacheKey(String url) {
    final id = extractFileId(url);
    if (id != null) return id;
    final match = RegExp(r'/attachment/[A-Za-z0-9_-]+/([0-9a-fA-F]{32})')
        .firstMatch(url);
    if (match != null) return match.group(1)!.toLowerCase();
    return md5.convert(utf8.encode(url)).toString();
  }

  Future<File> _imageFile(String key) async {
    if (!_safeKey.hasMatch(key)) {
      throw ArgumentError('非法的图片缓存键: $key');
    }
    final root = await _ensureRoot();
    return File('${root.path}/images/$key.bbs');
  }

  /// 轻量可逆混淆：叠加自定义文件头与 XOR 掩码，使磁盘文件不是可直接识别的图片。
  /// 保留原始字节（含 GIF/WebP 动图），APP 读取时还原，不损失动画与画质。
  @visibleForTesting
  static Uint8List encodeCacheBytes(Uint8List bytes) {
    final out = Uint8List(_cacheTag.length + 4 + bytes.length);
    out.setRange(0, _cacheTag.length, _cacheTag.codeUnits);
    out[_cacheTag.length] = bytes.length & 0xFF;
    out[_cacheTag.length + 1] = (bytes.length >> 8) & 0xFF;
    out[_cacheTag.length + 2] = (bytes.length >> 16) & 0xFF;
    out[_cacheTag.length + 3] = (bytes.length >> 24) & 0xFF;
    for (var i = 0; i < bytes.length; i++) {
      out[_cacheTag.length + 4 + i] = bytes[i] ^ _obfuscationKey[i % _obfuscationKey.length];
    }
    return out;
  }

  @visibleForTesting
  static Uint8List decodeCacheBytes(Uint8List stored) {
    final header = _cacheTag.length + 4;
    if (stored.length < header) return stored;
    for (var i = 0; i < _cacheTag.length; i++) {
      if (stored[i] != _cacheTag.codeUnits[i]) return stored; // 兼容旧版未混淆缓存
    }
    final length = stored[_cacheTag.length] |
        (stored[_cacheTag.length + 1] << 8) |
        (stored[_cacheTag.length + 2] << 16) |
        (stored[_cacheTag.length + 3] << 24);
    if (length != stored.length - header) return stored;
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = stored[header + i] ^ _obfuscationKey[i % _obfuscationKey.length];
    }
    return out;
  }

  /// Flutter 自带解码器支持 JPEG / PNG / GIF / WebP / BMP，不支持 AVIF。
  /// CDN 可能按 Accept 协商返回 AVIF，命中这类旧缓存时必须拒绝并重新下载。
  @visibleForTesting
  static bool isSupportedImage(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true; // JPEG
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 &&
        bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A) {
      return true; // PNG
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) {
      return true; // GIF
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return true; // WebP
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) return true; // BMP
    return false;
  }

  /// 只查本地，不发起网络请求。
  Future<Uint8List?> readLocal(String url) async {
    final key = cacheKey(url);
    try {
      final root = await _ensureRoot();
      File file = File('${root.path}/images/$key.bbs');
      if (!file.existsSync()) {
        // 兼容升级前无扩展名的旧缓存。
        final legacy = File('${root.path}/images/$key');
        if (legacy.existsSync()) file = legacy;
      }
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final decoded = decodeCacheBytes(bytes);
      if (decoded.isEmpty) return null;
      if (!isSupportedImage(decoded)) {
        // 清掉 AVIF 等无法解码的旧缓存，下次重新按 ACCEPT 协商下载。
        try {
          await file.delete();
        } catch (_) {}
        return null;
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasLocal(String url) async => await readLocal(url) != null;

  /// 读取图片：本地已有直接返回，否则经当前代理下载并按唯一 ID 落盘。
  /// 并发请求同一个 ID 时复用同一个下载任务。
  Future<Uint8List> load(String url) async {
    final local = await readLocal(url);
    if (local != null) return local;
    final key = cacheKey(url);
    final pending = _inflight[key];
    if (pending != null) return pending;
    final task = _downloadAndStore(url, key);
    _inflight[key] = task;
    try {
      return await task;
    } finally {
      _inflight.remove(key);
    }
  }

  /// 预热缓存（失败静默忽略，不影响页面展示）。
  Future<void> warm(String url) async {
    if (url.isEmpty) return;
    try {
      await load(url);
    } catch (_) {}
  }

  Future<Uint8List> _downloadAndStore(String url, String key) async {
    final uri = Uri.parse(url);
    final client = ProxyManager.instance.createHttpClient();
    try {
      final request = await client.getUrl(uri);
      // 不能声明接受 AVIF：CDN 会返回 AVIF，而 Flutter 内置解码器不支持，导致破图。
      request.headers.set('Accept', 'image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('图片下载失败 HTTP ${response.statusCode}: $url');
      }
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) {
        throw HttpException('图片内容为空: $url');
      }
      if (!isSupportedImage(bytes)) {
        throw HttpException('不支持的图片格式: $url');
      }
      final file = await _imageFile(key);
      // 临时文件名必须唯一，避免同一文件 ID 的不同取件码并发下载互相覆盖。
      final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsBytes(encodeCacheBytes(bytes));
      try {
        if (file.existsSync()) await file.delete();
        await tmp.rename(file.path);
      } catch (_) {
        // 目标文件被并发替换/删除时清理临时文件，保留已下载字节直接返回。
        try {
          if (tmp.existsSync()) await tmp.delete();
        } catch (_) {}
      }
      if (++_downloadCount % 20 == 0) _trimImages();
      return bytes;
    } finally {
      client.close();
    }
  }

  /// 控制图片缓存体积，按最近修改时间淘汰最旧文件。
  Future<void> _trimImages() async {
    try {
      final root = await _ensureRoot();
      final dir = Directory('${root.path}/images');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.tmp') && !f.path.endsWith('.nomedia'))
          .toList()
        ..sort((a, b) =>
            a.statSync().modified.compareTo(b.statSync().modified));
      int total = files.fold(0, (sum, f) => sum + f.statSync().size);
      for (final file in files) {
        if (total <= _maxImageBytes) break;
        final size = file.statSync().size;
        file.deleteSync();
        total -= size;
      }
    } catch (_) {}
  }

  ({int count, int bytes}) _statsOf(String subDir, bool Function(String path) keep) {
    try {
      final root = _root;
      if (root == null) return (count: 0, bytes: 0);
      final files = Directory('${root.path}/$subDir')
          .listSync()
          .whereType<File>()
          .where((f) => !keep(f.path))
          .toList();
      return (
        count: files.length,
        bytes: files.fold(0, (sum, f) => sum + f.statSync().size),
      );
    } catch (_) {
      return (count: 0, bytes: 0);
    }
  }

  /// 图片缓存统计（文件数、占用字节）。
  Future<({int count, int bytes})> imageCacheStats() async {
    try {
      await _ensureRoot();
    } catch (_) {}
    return _statsOf('images',
        (p) => p.endsWith('.tmp') || p.endsWith('.nomedia'));
  }

  /// 全部本地缓存统计（图片 + 帖子/版块等元数据），供「我的」与「系统说明」展示。
  Future<({int count, int bytes, int imageCount, int imageBytes, int metaCount, int metaBytes})>
      cacheStats() async {
    try {
      await _ensureRoot();
    } catch (_) {}
    final images = _statsOf('images',
        (p) => p.endsWith('.tmp') || p.endsWith('.nomedia'));
    final meta = _statsOf('meta', (p) => !p.endsWith('.json'));
    return (
      count: images.count + meta.count,
      bytes: images.bytes + meta.bytes,
      imageCount: images.count,
      imageBytes: images.bytes,
      metaCount: meta.count,
      metaBytes: meta.bytes,
    );
  }

  /// 清空图片缓存（保留元数据缓存，下次启动仍可秒显社区名与版块）。
  Future<void> clearImageCache() async {
    try {
      final root = await _ensureRoot();
      final dir = Directory('${root.path}/images');
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync()) {
        if (entity is File && !entity.path.endsWith('.nomedia')) {
          try {
            entity.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// 清空全部本地缓存：帖子主贴/回复、版块列表等元数据以及图片文件。
  /// 仅删除缓存目录内容，不动登录凭证（安全存储）与主题/字号等设置（SharedPreferences）。
  Future<void> clearAllCache() async {
    _meta.clear();
    try {
      final root = await _ensureRoot();
      for (final sub in const ['images', 'meta']) {
        final dir = Directory('${root.path}/$sub');
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync()) {
          if (entity is File && !entity.path.endsWith('.nomedia')) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }
}
