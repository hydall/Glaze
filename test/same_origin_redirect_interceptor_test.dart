import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/same_origin_redirect_interceptor.dart';

void main() {
  late HttpServer server;
  late String base;
  final hits = <({String method, String path, String? auth, String body})>[];

  setUp(() async {
    hits.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://${server.address.host}:${server.port}';
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      hits.add((
        method: req.method,
        path: req.uri.path,
        auth: req.headers.value('authorization'),
        body: body,
      ));
      final res = req.response;
      switch (req.uri.path) {
        case '/proxy/Key/v1/chat/completions':
          res.statusCode = 308;
          res.headers.set('location', '/proxy/key/v1/chat/completions');
        case '/proxy/key/v1/chat/completions':
          res.headers.contentType = ContentType.json;
          res.write('{"ok":true}');
        case '/temp':
          res.statusCode = 307;
          res.headers.set('location', '$base/proxy/key/v1/chat/completions');
        case '/found':
          res.statusCode = 302;
          res.headers.set('location', '/proxy/key/v1/chat/completions');
        case '/elsewhere':
          res.statusCode = 308;
          res.headers.set('location', 'http://example.invalid/v1');
        case '/loop':
          res.statusCode = 308;
          res.headers.set('location', '/loop2');
        case '/loop2':
          res.statusCode = 308;
          res.headers.set('location', '/loop');
        default:
          res.statusCode = 404;
      }
      await res.close();
    });
  });

  tearDown(() => server.close(force: true));

  Future<Response<dynamic>> post(String path, {ResponseType? type}) {
    final dio = createLlmDio(receiveTimeout: const Duration(seconds: 5));
    return dio.post<dynamic>(
      '$base$path',
      data: {'model': 'm'},
      options: Options(
        headers: {'Authorization': 'Bearer secret'},
        responseType: type,
      ),
    );
  }

  test('follows a same-origin 308, keeping method, key and body', () async {
    final res = await post('/proxy/Key/v1/chat/completions');
    expect(res.statusCode, 200);
    expect(res.data, {'ok': true});
    expect(hits, hasLength(2));
    expect(hits.last.method, 'POST');
    expect(hits.last.path, '/proxy/key/v1/chat/completions');
    expect(hits.last.auth, 'Bearer secret');
    expect(jsonDecode(hits.last.body), {'model': 'm'});
  });

  test('follows a same-origin 307 for a streamed response', () async {
    final res = await post('/temp', type: ResponseType.stream);
    expect(res.statusCode, 200);
    final body = res.data as ResponseBody;
    final text = await utf8.decoder.bind(body.stream.cast<List<int>>()).join();
    expect(text, '{"ok":true}');
  });

  test('does not follow a 302 on a POST', () async {
    await expectLater(
      post('/found'),
      throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'code', 302),
      ),
    );
    expect(hits, hasLength(1));
  });

  test('does not follow a redirect to another host', () async {
    await expectLater(
      post('/elsewhere'),
      throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'code', 308),
      ),
    );
    expect(hits, hasLength(1));
  });

  test('gives up on a redirect loop', () async {
    await expectLater(
      post('/loop'),
      throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'code', 308),
      ),
    );
    expect(hits, hasLength(6));
  });

  test('isSameOrigin', () {
    bool same(String a, String b) =>
        SameOriginRedirectInterceptor.isSameOrigin(Uri.parse(a), Uri.parse(b));
    expect(same('https://a.com/x', 'https://A.com/y'), isTrue);
    expect(same('http://a.com/x', 'https://a.com/x'), isTrue);
    expect(same('https://a.com/x', 'http://a.com/x'), isFalse);
    expect(same('https://a.com/x', 'https://b.com/x'), isFalse);
    expect(same('https://a.com/x', 'https://a.com:8443/x'), isFalse);
  });
}
