import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/core/app_permissions.dart';
import 'package:bbs_discuzx/core/proxy_manager.dart';
import 'package:bbs_discuzx/core/utils.dart';
import 'package:bbs_discuzx/data/models.dart';

const _md5 = '0123456789abcdef0123456789abcdef';
const _sign = 'fedcba9876543210fedcba9876543210';

String _code(String end, String middle, String sign, {bool urlSafe = true}) {
  final payload = utf8.encode('$end|$middle|$sign');
  return urlSafe
      ? base64Url.encode(payload).replaceAll('=', '')
      : base64.encode(payload);
}

void main() {
  group('Utils.extractFileId 解析 AOSS 临时取件地址', () {
    test('新版 base64url 取件码提取 32 位 MD5 唯一 ID', () {
      final code = _code('1790000000', _md5, _sign);
      final url = 'https://image.tuuz.cc/file/$code.jpg';
      expect(Utils.extractFileId(url), _md5);
      expect(Utils.cacheKey(url), _md5);
    });

    test('同一 MD5 到期时间/签名变化后仍然命中同一个缓存键', () {
      final a = 'https://image.tuuz.cc/file/${_code('1790000000', _md5, _sign)}.jpg';
      final b = 'https://cdn.example.com/file/${_code('1899999999', _md5, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')}.png';
      expect(Utils.extractFileId(a), _md5);
      expect(Utils.extractFileId(b), _md5);
      expect(Utils.cacheKey(a), Utils.cacheKey(b));
    });

    test('兼容旧版数字附件 id 与标准 base64（含 padding 与斜杠）', () {
      final url = 'https://image.tuuz.cc/file/${_code('1790000000', '42', _sign, urlSafe: false)}.jpg';
      expect(Utils.extractFileId(url), '42');
      expect(Utils.cacheKey(url), '42');
    });

    test('线上真实取件码（如 attach.tuuz.cc）提取稳定附件 ID', () {
      const url =
          'https://attach.tuuz.cc/file/MTc5OTA0NzE3NnwxMDA2NDY1MzIwfGY1NTYyZjU3MDQ0OTA4ZWMwODY3ZDk0ZDBkZDJlZDc4.jpg';
      expect(Utils.extractFileId(url), '1006465320');
      const avatar =
          'https://attach.tuuz.cc/file/MTc5ODc4ODY2OXwxMDA1MTQxOTQ2fDU2ZGE0OTE3OGJiNWRhZGQ5ZDczZDBiYWFhNjBjNTVh.jpg';
      expect(Utils.extractFileId(avatar), '1005141946');
    });

    test('兼容 query 参数 code 与永久 /attachment 地址', () {
      final code = _code('1790000000', _md5, _sign);
      expect(Utils.extractFileId('https://image.tuuz.cc/file?code=$code'), _md5);
      expect(
        Utils.cacheKey('https://image.tuuz.cc/attachment/stb_avatar/$_md5.jpg'),
        _md5,
      );
    });

    test('parsePickupCode 区分到期时间、稳定文件标识与签名三段', () {
      const end = '1799047176';
      const id = '1006465320';
      const sign = 'f5562f57044908ec0867d94d0dd2ed78';
      final url =
          'https://attach.tuuz.cc/file/${_code(end, id, sign)}.jpg';
      final parsed = Utils.parsePickupCode(url);
      expect(parsed, isNotNull);
      expect(parsed!.end, end);
      expect(parsed.idOrMd5, id);
      expect(parsed.sign, sign);
      expect(parsed.fileId, id);
      expect(parsed.sign, isNot(parsed.fileId));
    });

    test('签名随到期时间变化，缓存键仍取稳定的第二段', () {
      const id = '1006465320';
      final a = 'https://attach.tuuz.cc/file/${_code('1799047176', id, 'f5562f57044908ec0867d94d0dd2ed78')}.jpg';
      final b = 'https://attach.tuuz.cc/file/${_code('1799133576', id, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')}.jpg';
      expect(Utils.parsePickupCode(a)!.sign, isNot(Utils.parsePickupCode(b)!.sign));
      expect(Utils.cacheKey(a), Utils.cacheKey(b));
    });

    test('非 AOSS 图片退化为 URL 的 MD5，非法取件码返回 null', () {
      expect(Utils.extractFileId('https://example.com/a.jpg'), isNull);
      expect(Utils.extractFileId('https://image.tuuz.cc/file/not-base64!.jpg'), isNull);
      expect(Utils.cacheKey('https://example.com/a.jpg'), isNot('a.jpg'));
      expect(Utils.cacheKey('https://example.com/a.jpg'), hasLength(32));
    });
  });

  group('图片缓存轻量混淆与权限说明', () {
    test('缓存字节混淆后不再是图片头，读取时可逆还原', () {
      final original = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
      final stored = Utils.encodeCacheBytes(original);
      expect(stored[0], isNot(0xFF));
      expect(utf8.decode(stored.sublist(0, 5)), 'BBSC1');
      expect(Utils.decodeCacheBytes(stored), original);
      // 兼容升级前未混淆的旧缓存文件。
      expect(Utils.decodeCacheBytes(original), original);
    });

    test('权限说明覆盖摄像头、相册、麦克风与存储且均声明按需使用', () {
      expect(AppPermissions.items.map((e) => e.title), [
        '摄像头',
        '相册（图片/视频）',
        '麦克风',
        '存储（文件与缓存）',
      ]);
      for (final item in AppPermissions.items) {
        expect(item.android, contains('android.permission.'));
        expect(item.purpose, isNotEmpty);
      }
    });
  });

  group('ProxyConfig 与 ProxyManager', () {
    test('配置序列化往返并保持有效状态', () {
      const cfg = ProxyConfig(
        enabled: true,
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 1080,
        username: 'u',
        password: 'p',
      );
      final restored = ProxyConfig.fromJson(cfg.toJson());
      expect(restored.enabled, isTrue);
      expect(restored.type, ProxyType.socks5);
      expect(restored.address, '127.0.0.1:1080');
      expect(restored.valid, isTrue);
      expect(const ProxyConfig(enabled: true, host: 'x').valid, isFalse);
    });

    test('HTTP 代理与直连生成正确的 findProxy 指令', () {
      final client = HttpClient();
      addTearDown(client.close);
      const httpCfg = ProxyConfig(
        enabled: true,
        type: ProxyType.http,
        host: '127.0.0.1',
        port: 7890,
        username: 'u',
        password: 'p',
      );
      expect(
        ProxyManager.directive(httpCfg),
        'PROXY 127.0.0.1:7890',
      );
      expect(ProxyManager.directive(const ProxyConfig()), 'DIRECT');
      ProxyManager.instance.applyConfig(client, httpCfg);
      ProxyManager.instance.applyConfig(client, const ProxyConfig());
    });

    test('SOCKS5 代理可应用到 HttpClient 且不抛异常', () {
      final client = HttpClient();
      addTearDown(client.close);
      const socksCfg = ProxyConfig(
        enabled: true,
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 1080,
        username: 'u',
        password: 'p',
      );
      expect(ProxyManager.directive(socksCfg), 'DIRECT');
      ProxyManager.instance.applyConfig(client, socksCfg);
    });
  });

  test('isSupportedImage 拒绝 AVIF 并接受 Flutter 可解码格式', () {
    expect(Utils.isSupportedImage(Uint8List.fromList([
      0x00, 0x00, 0x00, 0x1C, 0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69, 0x66,
    ])), isFalse);
    expect(Utils.isSupportedImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), isTrue);
    expect(Utils.isSupportedImage(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])), isTrue);
    expect(Utils.isSupportedImage(Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61])), isTrue);
    expect(Utils.isSupportedImage(Uint8List.fromList([
      0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50,
    ])), isTrue);
    expect(Utils.isSupportedImage(Uint8List.fromList([0, 1, 2])), isFalse);
  });

  test('findForumInGroups 支持在缓存树中按 fid 查子版块', () {
    const groups = [
      ForumGroup(
        id: 1,
        name: '分类',
        forums: [
          Forum(
            fid: 10,
            name: '父版块',
            subforums: [Forum(fid: 11, name: '子版块')],
          ),
        ],
      ),
    ];
    expect(findForumInGroups(groups, 11)?.name, '子版块');
    expect(findForumInGroups(groups, 99), isNull);
  });
}
