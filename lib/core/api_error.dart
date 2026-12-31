class ApiException implements Exception {
  final int code;
  final String message;
  final dynamic data;

  const ApiException(this.code, this.message, [this.data]);

  bool get isAuthExpired => message == 'Auth_fail' || data == 'Auth_fail' || code == -1;

  @override
  String toString() => message;
}
