import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/config/api_config.dart';

void main() {
  test('发布渠道决定更新清单来源', () {
    final expected = const String.fromEnvironment(
      'BBS_RELEASE_CHANNEL',
      defaultValue: 'preview',
    );
    expect(ApiConfig.releaseChannel, expected);
    expect(ApiConfig.isStable, expected == 'stable');
    if (ApiConfig.isStable) {
      expect(
        ApiConfig.updateManifestUrl,
        contains('/releases/latest/download/version.json'),
      );
    } else {
      expect(
        ApiConfig.updateManifestUrl,
        contains('/releases/download/preview-latest/version.json'),
      );
    }
  });
}
