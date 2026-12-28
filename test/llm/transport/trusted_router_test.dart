import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/llm_protocol.dart';
import 'package:glaze_flutter/core/llm/transport/llm_provider.dart';
import 'package:glaze_flutter/core/llm/transport/openai_chat_transport.dart';
import 'package:glaze_flutter/core/services/api_connection_tester.dart';

/// Answers the model list with [models] and the key check with [keyStatus].
class _Adapter implements HttpClientAdapter {
  _Adapter({this.models = const [], this.keyStatus = 200});

  final List<Object> models;
  final int keyStatus;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final isKeyCheck = options.uri.path.endsWith('/key');
    return ResponseBody.fromBytes(
      utf8.encode(jsonEncode({'data': isKeyCheck ? 'ok' : models})),
      isKeyCheck ? keyStatus : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _model(String id, Object? output) => {
  'id': id,
  'architecture': {'output_modalities': output},
};

void main() {
  final endpoint = LlmProvider.defaultEndpoint(LlmProvider.trustedRouter)!;

  test('the model list is read without the key', () async {
    final adapter = _Adapter(
      models: [
        _model('text', ['text']),
        _model('picture-and-text', ['image', 'text']),
        _model('embedding', ['embeddings']),
        _model('picture', ['image']),
        _model('odd', 'text'),
        {'id': 'bare'},
        {'id': 'odd-architecture', 'architecture': 7},
      ],
    );
    final dio = Dio()..httpClientAdapter = adapter;

    final models = await OpenAiChatTransport(
      dio: dio,
    ).fetchModels(endpoint: '$endpoint/chat/completions', apiKey: 'sk-tr-x');

    final request = adapter.requests.single;
    expect(
      request.uri.toString(),
      'https://api.trustedrouter.com/v1/models?view=compact',
    );
    expect(request.headers.containsKey('Authorization'), isFalse);
    expect(models.map((m) => m['id']), [
      'text',
      'picture-and-text',
      'embedding',
      'odd',
      'bare',
      'odd-architecture',
    ]);
  });

  test('other hosts are still asked for their models with the key', () async {
    final adapter = _Adapter(
      models: [
        _model('picture', ['image']),
      ],
    );
    final dio = Dio()..httpClientAdapter = adapter;

    final models = await OpenAiChatTransport(
      dio: dio,
    ).fetchModels(endpoint: 'https://api.deepseek.com/v1', apiKey: 'sk-x');

    final request = adapter.requests.single;
    expect(request.uri.toString(), 'https://api.deepseek.com/v1/models');
    expect(request.headers['Authorization'], 'Bearer sk-x');
    expect(models, hasLength(1));
  });

  group('connection test', () {
    Future<(ApiTestResult, _Adapter)> run(int keyStatus) async {
      final adapter = _Adapter(
        models: [
          _model('m', ['text']),
        ],
        keyStatus: keyStatus,
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final result =
          await ApiConnectionTester(
            dio: dio,
            pickTransport: (_) => OpenAiChatTransport(dio: dio),
          ).testLlm(
            endpoint: endpoint,
            apiKey: 'sk-tr-x',
            model: 'm',
            protocol: LlmProtocol.customChatCompletion,
          );
      return (result, adapter);
    }

    test('fails on a key the service refuses', () async {
      final (result, adapter) = await run(401);
      expect(result, isA<ApiTestFailure>());
      final request = adapter.requests.single;
      expect(request.uri.toString(), 'https://api.trustedrouter.com/v1/key');
      expect(request.headers['Authorization'], 'Bearer sk-tr-x');
    });

    test('goes on to the model list with a good one', () async {
      final (result, adapter) = await run(200);
      expect(
        (result as ApiTestSuccess).message,
        'Connection successful! Model "m" found.',
      );
      expect(adapter.requests, hasLength(2));
    });
  });
}
