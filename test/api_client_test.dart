import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bbs_discuzx/core/api_client.dart';
import 'package:bbs_discuzx/core/api_error.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  final ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _ret(Object body, [int status = 200]) =>
    ResponseBody.fromString(jsonEncode(body), status,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});

void main() {
  test('RET 响应拆包并注入 uid/token 请求头', () async {
    final adapter = _FakeAdapter((_) => _ret({
          'code': 0,
          'data': {'uid': 3, 'token': 'tok'},
          'echo': 'ok',
        }));
    final client = ApiClient(baseUrl: 'https://example.com/api');
    client.httpClientAdapter = adapter;
    client.setCredentials(uid: '3', token: 'tok');

    final data = await client.get('/auth/login');
    expect(data['uid'], 3);
    expect(adapter.requests.single.headers['uid'], '3');
    expect(adapter.requests.single.headers['token'], 'tok');
  });

  test('Auth_fail 触发回调并抛出 ApiException', () async {
    final adapter = _FakeAdapter((_) => _ret({
          'code': -1,
          'data': 'Auth_fail',
          'echo': 'Auth_fail',
        }));
    var expired = false;
    final client = ApiClient(
      baseUrl: 'https://example.com/api',
      onAuthExpired: () => expired = true,
    );
    client.httpClientAdapter = adapter;
    client.setCredentials(uid: '3', token: 'bad');

    await expectLater(client.get('/user/profile'), throwsA(isA<ApiException>()));
    expect(expired, isTrue);
  });

  test('登录请求携带 mobile 渠道参数', () async {
    final adapter = _FakeAdapter((_) => _ret({'code': 0, 'data': {'ok': true}}));
    final client = ApiClient(baseUrl: 'https://example.com/api');
    client.httpClientAdapter = adapter;
    await client.post('/auth/login', data: {'client': 'mobile'});
    expect(adapter.requests.single.data['client'], 'mobile');
  });
}
