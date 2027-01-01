import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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

    test('非 AOSS 图片退化为 URL 的 MD5，非法取件码返回 null', () {
      expect(Utils.extractFileId('https://example.com/a.jpg'), isNull);
      expect(Utils.extractFileId('https://image.tuuz.cc/file/not-base64!.jpg'), isNull);
      expect(Utils.cacheKey('https://example.com/a.jpg'), isNot('a.jpg'));
      expect(Utils.cacheKey('https://example.com/a.jpg'), hasLength(32));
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
