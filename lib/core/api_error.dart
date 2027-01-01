class ApiException implements Exception {
  final int code;
  final String message;
  final dynamic data;

  const ApiException(this.code, this.message, [this.data]);

  bool get isAuthExpired => message == 'Auth_fail' || data == 'Auth_fail' || code == -1;

  /// 版块访问权限不足（详情/主题列表/搜索均返回 403）。
  bool get isForumAccessDenied => code == 403;

  /// 403 响应附带的版块可见范围：0 游客可见，1 登录用户可见，2 LV1+ 可见。
  int? get viewScope => _intOf('view_scope');

  /// 403 响应附带的看帖等级门槛。
  int? get viewLevel => _intOf('view_level');

  int? _intOf(String key) {
    if (data is! Map) return null;
    final raw = (data as Map)[key];
    final n = raw is int ? raw : int.tryParse('$raw');
    return n;
  }

  @override
  String toString() => message;
}

/// 版块访问权限不足时的展示决策：未登录时「需要登录」优先于看帖等级；
/// 已登录后才按 User Level 展示后端返回的等级门槛文案。
class ForumAccessDenied {
  const ForumAccessDenied({required this.message, required this.needLogin});

  final String message;
  final bool needLogin;
}

ForumAccessDenied forumAccessDeniedOf({
  required bool isLogin,
  required ApiException error,
}) {
  if (!isLogin) {
    return const ForumAccessDenied(
      message: '登录后即可查看该版块',
      needLogin: true,
    );
  }
  return ForumAccessDenied(
    message: error.message.isEmpty ? '该版块需要更高等级才能访问' : error.message,
    needLogin: false,
  );
}
