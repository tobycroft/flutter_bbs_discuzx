import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/core/app_update.dart';

void main() {
  const manifest = '''
  {
    "version_code": 1799570000,
    "version_name": "1.0.0",
    "tag": "v20261231095131",
    "apk_url": "https://github.com/tobycroft/flutter_bbs_discuzx/releases/download/v20261231095131/bbs_discuzx-v20261231095131.apk",
    "apk_sha256": "6ae7f906e832c0370405d95dc56aa5ffd7afe38ba5183870c4626f9b503c3a24",
    "apk_size": 59700000,
    "mandatory": false,
    "min_supported": 1,
    "notes": "bbs_discuzx v20261231095131",
    "published_at": "2026-12-31T09:51:31Z",
    "channel": "preview"
  }
  ''';

  test('AppUpdateInfo.parse 解析 workflow 产出的 version.json', () {
    final info = AppUpdateInfo.parse(manifest);
    expect(info.versionCode, 1799570000);
    expect(info.versionName, '1.0.0');
    expect(info.tag, 'v20261231095131');
    expect(info.apkUrl, contains('bbs_discuzx-v20261231095131.apk'));
    expect(info.apkSha256.length, 64);
    expect(info.apkSize, 59700000);
    expect(info.mandatory, isFalse);
    expect(info.minSupported, 1);
    expect(info.displayVersion, 'v1.0.0 (v20261231095131)');
    expect(info.channel, 'preview');
  });

  test('渠道不匹配时不跨渠道提示更新', () {
    final preview = AppUpdateInfo.parse(manifest);
    expect(
      shouldPromptUpdate(remote: preview, currentCode: 1, channel: 'preview'),
      isTrue,
    );
    expect(
      shouldPromptUpdate(remote: preview, currentCode: 1, channel: 'stable'),
      isFalse,
    );
    expect(
      shouldPromptUpdate(remote: preview, currentCode: 1, channel: ''),
      isTrue,
    );
    final legacy = AppUpdateInfo(
      versionCode: 1799570000,
      versionName: '1.0.0',
      tag: 'v1',
      apkUrl: 'https://example.com/a.apk',
    );
    expect(
      shouldPromptUpdate(remote: legacy, currentCode: 1, channel: 'stable'),
      isTrue,
    );
  });

  test('AppUpdateInfo.parse 容忍缺字段与非法 JSON', () {
    final minimal = AppUpdateInfo.fromJson({'version_code': '42', 'tag': 'v2'});
    expect(minimal.versionCode, 42);
    expect(minimal.minSupported, 1);
    expect(minimal.apkSha256, '');
    expect(() => AppUpdateInfo.parse('[]'), throwsFormatException);
  });

  test('版本比较与跳过逻辑', () {
    final info = AppUpdateInfo.parse(manifest);
    expect(shouldPromptUpdate(remote: info, currentCode: 1799560000), isTrue);
    expect(shouldPromptUpdate(remote: info, currentCode: 1799570000), isFalse);
    expect(shouldPromptUpdate(remote: info, currentCode: 1799580000), isFalse);
    expect(
      shouldPromptUpdate(remote: info, currentCode: 1799560000, skippedCode: 1799570000),
      isFalse,
    );
    expect(
      shouldPromptUpdate(
        remote: info,
        currentCode: 1799560000,
        skippedCode: 1799570000,
        ignoreSkip: true,
      ),
      isTrue,
    );
    expect(isMandatoryUpdate(info, 1799560000), isFalse);
    expect(
      isMandatoryUpdate(
        AppUpdateInfo(
          versionCode: 1799570000,
          versionName: '1.0.0',
          tag: 'v20261231095131',
          apkUrl: 'https://example.com/a.apk',
          minSupported: 1799570000,
        ),
        1799560000,
      ),
      isTrue,
    );
  });
}
