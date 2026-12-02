import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_connection_service.dart';

void main() {
  Future<HttpServer> startServer(
    Future<void> Function(HttpRequest request) handler,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handler);
    addTearDown(() => server.close(force: true));
    return server;
  }

  test('fetches and filters OpenAI-compatible image models', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/v1/models');
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer key',
      );
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'data': [
            {'id': 'dall-e-3'},
            {'id': 'gpt-image-1'},
            {'id': 'sora-2'},
            {'id': 'chat-model'},
          ],
        }),
      );
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    final models = await service.fetchOpenAiModels(
      settings: ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'http://${server.address.address}:${server.port}',
        customApiKey: 'key',
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );

    expect(models, ['dall-e-3', 'gpt-image-1']);
  });

  test(
    'checks a Gemini generateContent endpoint through its models route',
    () async {
      final server = await startServer((request) async {
        expect(request.uri.path, '/v1beta/models');
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer key',
        );
        request.response.headers.contentType = ContentType.json;
        request.response.write('{}');
        await request.response.close();
      });
      final service = ImageGenConnectionService();
      addTearDown(service.dispose);

      await service.checkConnection(
        settings: ImageGenSettings(
          apiType: ImageGenApiType.gemini,
          useSameEndpoint: false,
          customEndpoint: 'http://${server.address.address}:${server.port}',
          customApiKey: 'key',
        ),
        llmEndpoint: '',
        llmApiKey: '',
      );
    },
  );

  test('checks a Gemini proxy with x-goog-api-key when switched on', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/v1beta/models');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      expect(request.headers.value('x-goog-api-key'), 'key');
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    await service.checkConnection(
      settings: ImageGenSettings(
        apiType: ImageGenApiType.gemini,
        useSameEndpoint: false,
        customEndpoint: 'http://${server.address.address}:${server.port}',
        customApiKey: 'key',
        geminiGoogleKeyHeader: true,
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );
  });

  test('checks an OpenAI-compatible server that needs no key', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/v1/models');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"data": []}');
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    await service.checkConnection(
      settings: ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: 'http://${server.address.address}:${server.port}',
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );
  });

  test('checks a ComfyUI server through /system_stats', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/system_stats');
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    await service.checkConnection(
      settings: ImageGenSettings(
        apiType: ImageGenApiType.comfyui,
        comfyui: ComfyUiImageSettings(
          endpoint: 'http://${server.address.address}:${server.port}',
        ),
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );
  });

  test('checks TensorArt with an empty task query', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/openworks/v1/task/query');
      expect(request.headers.value('Echo-Access-Key'), 'ak_tensor_test');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': '0',
          'data': {'tasks': <Object>[]},
        }),
      );
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    await service.checkConnection(
      settings: ImageGenSettings(
        apiType: ImageGenApiType.tensorart,
        tensorart: TensorArtImageSettings(
          accessKey: 'ak_tensor_test',
          endpoint:
              'http://${server.address.address}:${server.port}/openworks/v1',
        ),
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );
  });

  test('lists ComfyUI loader entries from /object_info', () async {
    final server = await startServer((request) async {
      expect(request.uri.path, '/object_info');
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'CheckpointLoaderSimple': {
            'input': {
              'required': {
                'ckpt_name': [
                  ['a.safetensors', 'b.safetensors'],
                ],
              },
            },
          },
          'UNETLoader': {
            'input': {
              'required': {
                'unet_name': [
                  ['u.safetensors'],
                ],
              },
            },
          },
        }),
      );
      await request.response.close();
    });
    final service = ImageGenConnectionService();
    addTearDown(service.dispose);

    final models = await service.fetchComfyUiModels(
      ImageGenSettings(
        apiType: ImageGenApiType.comfyui,
        comfyui: ComfyUiImageSettings(
          endpoint: 'http://${server.address.address}:${server.port}',
        ),
      ),
    );

    expect(models, ['a.safetensors', 'b.safetensors', 'u.safetensors']);
  });
}
