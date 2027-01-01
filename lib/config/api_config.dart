/// 编译期接口配置。
///
/// 接口地址不写入代码库，仅在编译期通过 --dart-define 注入：
///   flutter run --dart-define=BBS_API_BASE_URL=API_BASE --dart-define=BBS_WS_URL=WS_BASE
/// CI 构建从 GitHub Actions Secrets（BBS_API_BASE_URL / BBS_WS_URL）读取。
class ApiConfig {
  static const String baseUrl = String.fromEnvironment('BBS_API_BASE_URL');

  static const String wsUrl = String.fromEnvironment('BBS_WS_URL');

  /// 手机端登录渠道：与电脑端（web）各自独立维护单管理员在线。
  static const String loginChannel = 'mobile';

  /// 发布渠道：stable（正式版）/ preview（线下测试版），由构建流程编译期注入。
  /// 线上 CI 固定 stable；线下调试可用 --dart-define=BBS_RELEASE_CHANNEL=preview 切换。
  static const String releaseChannel = String.fromEnvironment(
    'BBS_RELEASE_CHANNEL',
    defaultValue: 'stable',
  );

  static const bool isStable = releaseChannel == 'stable';

  /// 自动更新清单：正式版读 GitHub latest release，
  /// 线下测试版读固定 preview-latest release，两渠道互不串包。
  /// 本地联调可用 --dart-define=BBS_UPDATE_MANIFEST_URL 覆盖。
  static const String updateManifestUrl = String.fromEnvironment(
    'BBS_UPDATE_MANIFEST_URL',
    defaultValue: isStable
        ? 'https://github.com/tobycroft/flutter_bbs_discuzx/releases/latest/download/version.json'
        : 'https://github.com/tobycroft/flutter_bbs_discuzx/releases/download/preview-latest/version.json',
  );
}
