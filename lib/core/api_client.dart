import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

import 'api_error.dart';
import 'proxy_manager.dart';
import '../config/api_config.dart';

/// 统一 RET 响应封装：HTTP 200 + {code, data, echo}，code == 0 时返回 data。
/// 登录态按后端 LoginedController 的 Header 模式携带 uid / token。
class ApiClient {
  ApiClient({String? baseUrl, this.onAuthExpired}) {
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl ?? ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        'Accept': 'application/json',
        'X-Client-Channel': ApiConfig.loginChannel,
      },
    ));
    _dio.httpClientAdapter = _buildAdapter();
    ProxyManager.instance.addListener((_) {
      final current = _dio.httpClientAdapter;
      if (current is IOHttpClientAdapter) {
        _dio.httpClientAdapter = _buildAdapter();
        current.close();
      }
    });
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        if (uid.isNotEmpty && token.isNotEmpty) {
          options.headers['uid'] = uid;
          options.headers['token'] = token;
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        final body = response.data;
        if (body is Map && body.containsKey('code')) {
          final code = _intOf(body['code']);
          if (code == 0) {
            response.data = body['data'];
            handler.next(response);
            return;
          }
          final rawEcho = body['echo'] ?? body['data'];
          final msg = rawEcho == null || '$rawEcho'.isEmpty ? '请求失败' : '$rawEcho';
          if (msg == 'Auth_fail' || body['data'] == 'Auth_fail') {
            onAuthExpired?.call();
            handler.reject(DioException(
              requestOptions: response.requestOptions,
              error: ApiException(-1, '登录已失效，请重新登录'),
            ));
            return;
          }
          handler.reject(DioException(
            requestOptions: response.requestOptions,
            error: ApiException(code, msg, body['data']),
          ));
          return;
        }
        handler.next(response);
      },
      onError: (error, handler) {
        debugPrint(
          '[API] ${error.requestOptions.method} ${error.requestOptions.uri} '
          '-> ${error.type}: ${error.error}',
        );
        final msg = switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.receiveTimeout ||
          DioExceptionType.sendTimeout => '网络超时，请稍后重试',
          DioExceptionType.connectionError => '网络连接失败，请检查网络',
          _ => error.response?.data is Map
              ? '${(error.response!.data as Map)['echo'] ?? error.message}'
              : (error.message ?? '网络异常'),
        };
        handler.reject(DioException(
          requestOptions: error.requestOptions,
          error: ApiException(error.response?.statusCode ?? -1, msg),
        ));
      },
    ));
  }

  late final Dio _dio;
  set httpClientAdapter(HttpClientAdapter adapter) => _dio.httpClientAdapter = adapter;

  static IOHttpClientAdapter _buildAdapter() =>
      IOHttpClientAdapter(
        createHttpClient: () => ProxyManager.instance.createHttpClient(),
      );
  String uid = '';
  String token = '';
  final VoidCallback? onAuthExpired;

  /// 当前登录 uid，供仓库层按账号隔离本地缓存（游客为空）。
  /// 每个 ApiClient 实例由 AuthNotifier 同步维护此静态值，使静态缓存读取器
  /// 无需持有 Provider 引用也能定位到当前账号的缓存键。
  static String currentUid = '';

  void setCredentials({required String uid, required String token}) {
    this.uid = uid;
    this.token = token;
    currentUid = uid;
  }

  void clearCredentials() {
    uid = '';
    token = '';
    currentUid = '';
  }

  Future<dynamic> _run(Future<Response<dynamic>> Function() request) async {
    try {
      return (await request()).data;
    } on DioException catch (e) {
      if (e.error is ApiException) throw e.error!;
      throw ApiException(e.response?.statusCode ?? -1, e.message ?? '网络异常');
    }
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
    CancelToken? cancelToken,
  }) =>
      _run(() => _dio.get<dynamic>(
            path,
            queryParameters: queryParameters,
            options: headers == null ? null : Options(headers: headers),
            cancelToken: cancelToken,
          ));

  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) =>
      _run(() => _dio.post<dynamic>(
            path,
            data: data,
            queryParameters: queryParameters,
          ));

  Future<dynamic> put(String path, {Object? data}) =>
      _run(() => _dio.put<dynamic>(path, data: data));

  Future<dynamic> delete(String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) =>
      _run(() => _dio.delete<dynamic>(
            path,
            data: data,
            queryParameters: queryParameters,
          ));

  static int _intOf(dynamic v) {
    if (v is int) return v;
    return int.tryParse('$v') ?? -1;
  }
}

/// 从任意后端响应里安全取异常信息。
String errorMessage(Object error) {
  if (error is ApiException) return error.message;
  return '$error';
}
