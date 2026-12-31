/// 编译期接口配置。
///
/// 默认走正式站同域 /api（Nginx 反代到 Go 后端 /v1）；
/// 本地联调可传：
///   flutter run --dart-define=BBS_API_BASE_URL=http://127.0.0.1:8081/v1
class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'BBS_API_BASE_URL',
    defaultValue: 'https://stboy.tuuz.fun/api',
  );

  static const String wsUrl = String.fromEnvironment(
    'BBS_WS_URL',
    defaultValue: 'wss://stboy.tuuz.fun/ws',
  );

  /// 手机端登录渠道：与电脑端（web）各自独立维护单管理员在线。
  static const String loginChannel = 'mobile';

  /// 发布渠道：stable（正式版）/ preview（测试版），由构建流程编译期注入。
  static const String releaseChannel = String.fromEnvironment(
    'BBS_RELEASE_CHANNEL',
    defaultValue: 'preview',
  );

  static const bool isStable = releaseChannel == 'stable';

  /// 自动更新清单：正式版读 GitHub latest release，
  /// 测试版读固定 preview-latest release，两渠道互不串包。
  /// 本地联调可用 --dart-define=BBS_UPDATE_MANIFEST_URL 覆盖。
  static const String updateManifestUrl = String.fromEnvironment(
    'BBS_UPDATE_MANIFEST_URL',
    defaultValue: isStable
        ? 'https://github.com/tobycroft/flutter_bbs_discuzx/releases/latest/download/version.json'
        : 'https://github.com/tobycroft/flutter_bbs_discuzx/releases/download/preview-latest/version.json',
  );
}
