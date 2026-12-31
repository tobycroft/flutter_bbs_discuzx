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
}
