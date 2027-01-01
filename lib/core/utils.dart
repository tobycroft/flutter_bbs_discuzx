import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'proxy_manager.dart';

/// 论坛本地缓存工具。
///
/// 图片统一按 AOSS 取件码里的文件唯一 ID（32 位 MD5，旧版为数字附件 ID）落盘，
/// 不按临时 base64 文件名缓存；文件放在 APP 私有 support 目录且不带图片扩展名，
/// 不会被系统相册/媒体库扫描到，同时避免每次从 CDN 重复下载。
class Utils {
  Utils._();

  static final Utils instance = Utils._();

  static final RegExp _hex32 = RegExp(r'^[0-9a-fA-F]{32}$');
  static final RegExp _digits = RegExp(r'^[0-9]{1,20}$');
  static final RegExp _safeKey = RegExp(r'^[0-9a-fA-F]{1,32}$');
  static const int _maxImageBytes = 400 * 1024 * 1024;

  Directory? _root;
  final Map<String, dynamic> _meta = {};
  final Map<String, Future<Uint8List>> _inflight = {};
  int _downloadCount = 0;

  /// 启动时预加载私有缓存目录与元数据，保证首帧即可显示社区名称与版块。
  Future<void> init() async {
    final root = await _ensureRoot();
    final metaDir = Directory('${root.path}/meta');
    if (!metaDir.existsSync()) metaDir.createSync(recursive: true);
    for (final entity in metaDir.listSync()) {
      if (entity is File && entity.path.endsWith('.json')) {
        try {
          final decoded = jsonDecode(await entity.readAsString());
          if (decoded is Map<String, dynamic>) {
            _meta[entity.path.split(Platform.pathSeparator).last
                .replaceFirst('.json', '')] = decoded;
          }
        } catch (_) {
          // 忽略损坏的单个缓存文件。
        }
      }
    }
  }

  Future<Directory> _ensureRoot() async {
    final cached = _root;
    if (cached != null) return cached;
    final base = await getApplicationSupportDirectory();
    final root = Directory('${base.path}/.bbs_cache');
    if (!root.existsSync()) root.createSync(recursive: true);
    final images = Directory('${root.path}/images');
    if (!images.existsSync()) images.createSync(recursive: true);
    final meta = Directory('${root.path}/meta');
    if (!meta.existsSync()) meta.createSync(recursive: true);
    return _root = root;
  }

  /// 同步读取启动阶段已预加载的元数据（无磁盘 IO）。
  T? readMeta<T>(String key, T Function(dynamic raw) decoder) {
    final raw = _meta[key];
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
      final file = File('${root.path}/meta/$key.json');
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(data));
      if (file.existsSync()) await file.delete();
      await tmp.rename(file.path);
    } catch (_) {
      // 缓存写入失败不影响正常浏览。
    }
  }

  /// 从 AOSS 临时取件地址解析文件唯一 ID。
  ///
  /// 后端签发的地址形如：
  ///   https://image.tuuz.cc/file/{base64url(end|md5|sign)}.jpg
  /// 旧版取件码第二段为数字附件 id，新版为 32 位文件 MD5；
  /// 二者都在签名有效期内保持不变，而末尾的 base64 文件名会随到期时间变化。
  /// 解析失败返回 null。
  static String? extractFileId(String raw) {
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
    final id = parts[1].toLowerCase();
    if (_hex32.hasMatch(id) || _digits.hasMatch(id)) return id;
    return null;
  }

  /// 计算图片的本地存储键：优先用 AOSS 唯一 ID，兼容永久 /attachment 地址，
  /// 其余图片退化为完整 URL 的 MD5，同样不依赖临时文件名。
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
    return File('${root.path}/images/$key');
  }

  /// 只查本地，不发起网络请求。
  Future<Uint8List?> readLocal(String url) async {
    final key = cacheKey(url);
    try {
      final file = await _imageFile(key);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      return bytes;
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
      request.headers.set('Accept', 'image/avif,image/webp,image/*,*/*;q=0.8');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('图片下载失败 HTTP ${response.statusCode}: $url');
      }
      final bytes = await consolidateHttpClientResponseBytes(response);
      if (bytes.isEmpty) {
        throw HttpException('图片内容为空: $url');
      }
      final file = await _imageFile(key);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes);
      if (file.existsSync()) await file.delete();
      await tmp.rename(file.path);
      if (++_downloadCount % 20 == 0) _trimImages();
      return bytes;
    } finally {
      client.close();
    }
  }

  /// 控制私有图片缓存体积，按最近修改时间淘汰最旧文件。
  Future<void> _trimImages() async {
    try {
      final root = await _ensureRoot();
      final dir = Directory('${root.path}/images');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.tmp'))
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
}
