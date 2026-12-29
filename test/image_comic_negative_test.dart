import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

const _own = 'bad hands, text, multiple views';

/// What the services that take a negative prompt receive for a comic page.
void main() {
  Future<String> negativeSent(
    ImageGenSettings Function(String endpoint) settings,
    String prompt,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    late Map<String, dynamic> body;
    server.listen((request) async {
      body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'images': [_png],
          'data': [
            {'b64_json': _png},
          ],
        }),
      );
      await request.response.close();
    });
    await ImageGenService(ImageStorageService(Directory.systemTemp.path))
        .generateImage(
          settings: settings('http://127.0.0.1:${server.port}'),
          prompt: prompt,
          llmEndpoint: '',
          llmApiKey: '',
          llmModel: '',
        )
        // Only the request matters here.
        .then((_) {}, onError: (_) {});
    final parameters = body['parameters'];
    return (parameters is Map ? parameters : body)['negative_prompt'] as String;
  }

  final services = <String, ImageGenSettings Function(String endpoint)>{
    'NovelAI': (url) => ImageGenSettings(
      enabled: true,
      apiType: ImageGenApiType.novelai,
      novelai: NovelAIImageSettings(
        apiKey: 'k',
        endpoint: url,
        model: 'nai-diffusion-4-5-full',
        negativePrompt: _own,
      ),
    ),
    'a reseller of NovelAI': (url) => ImageGenSettings(
      enabled: true,
      useSameEndpoint: false,
      customEndpoint: '$url/v1',
      customApiKey: 'k',
      customModel: 'nai-v5-medium-image',
      resoldNovelAINegative: _own,
    ),
    'Forge': (url) => ImageGenSettings(
      enabled: true,
      apiType: ImageGenApiType.a1111,
      a1111: A1111ImageSettings(endpoint: url, negativePrompt: _own),
    ),
  };

  for (final MapEntry(key: name, value: settings) in services.entries) {
    test('$name: a comic page is not told to have no frames', () async {
      final comic = await negativeSent(settings, '1boy, comic, «Hi»');
      expect(comic, contains('bad hands'));
      expect(comic, isNot(contains('multiple views')));
      expect(comic, isNot(contains('blank page')));
      expect(comic, isNot(contains('text')));

      final single = await negativeSent(settings, '1boy, solo');
      expect(single, contains('text, multiple views'));
    });
  }
}
