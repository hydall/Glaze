import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/services/routmy_image_provider.dart';

void main() {
  Future<({RoutmyImageProvider provider, Future<Map<String, dynamic>> request})>
  createProvider(Map<String, dynamic> responseBody) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final request = server.first.then((httpRequest) async {
      final body =
          jsonDecode(await utf8.decoder.bind(httpRequest).join())
              as Map<String, dynamic>;
      httpRequest.response.headers.contentType = ContentType.json;
      httpRequest.response.write(jsonEncode(responseBody));
      await httpRequest.response.close();
      return body;
    });
    return (
      provider: RoutmyImageProvider(
        baseUrl: 'http://${server.address.host}:${server.port}',
      ),
      request: request,
    );
  }

  group('RoutmyImageProvider routing', () {
    test('generation-only models drop references', () async {
      final fixture = await createProvider({
        'data': [
          {'b64_json': 'AQ=='},
        ],
      });

      final bytes = await fixture.provider.generate(
        apiKey: 'test-key',
        model: 'google/gemini-3.1-flash-image-preview',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '1K',
        quality: 'standard',
        referenceImages: const ['aW1n'],
      );
      final request = await fixture.request;

      expect(bytes, [1]);
      expect(request, isNot(contains('image')));
    });

    test('edit-capable models send references to /v1/images/edits', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <HttpRequest>[];
      final bodies = <String>[];
      server.listen((request) async {
        requests.add(request);
        bodies.add(await utf8.decoder.bind(request).join());
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'data': [
              {'b64_json': 'AQ=='},
            ],
          }),
        );
        await request.response.close();
      });

      final provider = RoutmyImageProvider(
        baseUrl: 'http://${server.address.host}:${server.port}',
      );
      final bytes = await provider.generate(
        apiKey: 'test-key',
        model: 'openai/gpt-image-2',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '1K',
        quality: 'standard',
        referenceImages: const ['aW1n'],
      );

      expect(requests.single.uri.path, '/v1/images/edits');
      expect(
        requests.single.headers.contentType?.mimeType,
        'multipart/form-data',
      );
      expect(bodies.single, contains('name="image"'));
      expect(bytes, [1]);
    });
  });

  group('RoutmyImageProvider NovelAI contract', () {
    for (final (ratio, size) in [
      ('3:4', '896x1152'),
      ('2:3', '832x1216'),
      ('16:9', '1344x768'),
      ('1:1', '1024x1024'),
      // No frame of its own: the closest one.
      ('4:5', '896x1152'),
      ('21:9', '1344x768'),
    ]) {
      test('asks for $ratio as a size', () async {
        final fixture = await createProvider({
          'data': [
            {'b64_json': 'AQ=='},
          ],
        });

        await fixture.provider.generate(
          apiKey: 'test-key',
          model: 'novelai/nai-diffusion-5-full@main',
          prompt: '1girl, solo',
          aspectRatio: ratio,
          imageSize: '4K',
          quality: 'hd',
          extraFields: const {'negative_prompt': 'lowres'},
        );
        final request = await fixture.request;

        expect(request['size'], size);
        expect(request['negative_prompt'], 'lowres');
        expect(request, isNot(contains('image_config')));
        expect(request, isNot(contains('quality')));
      });
    }
  });

  group('RoutmyImageProvider Seedream contract', () {
    test('normalizes 4K to 2K and omits generic quality', () async {
      final fixture = await createProvider({
        'data': [
          {'b64_json': 'AQ=='},
        ],
      });

      final bytes = await fixture.provider.generate(
        apiKey: 'test-key',
        model: 'bytedance/seedream-5.0-pro',
        prompt: 'test prompt',
        aspectRatio: '16:9',
        imageSize: '4K',
        quality: 'hd',
      );
      final request = await fixture.request;

      expect(bytes, [1]);
      expect(request['model'], 'bytedance/seedream-5.0-pro');
      expect(request['n'], 1);
      expect(request['image_config'], {
        'aspect_ratio': '16:9',
        'image_size': '2K',
      });
      expect(request, isNot(contains('quality')));
    });

    test('keeps generic quality for non-Seedream image models', () async {
      final fixture = await createProvider({
        'data': [
          {'b64_json': 'AQ=='},
        ],
      });

      await fixture.provider.generate(
        apiKey: 'test-key',
        model: 'meta/muse-spark-1.1',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '4K',
        quality: 'hd',
      );
      final request = await fixture.request;

      expect(request['image_config'], {
        'aspect_ratio': '1:1',
        'image_size': '4K',
      });
      expect(request['quality'], 'high');
    });
  });

  group('RoutmyImageProvider response parsing', () {
    test('downloads bytes from a URL response', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final baseUrl = 'http://${server.address.host}:${server.port}';
      final requests = <String>[];
      server.listen((request) async {
        requests.add('${request.method} ${request.uri.path}');
        await request.drain<void>();
        if (request.uri.path == '/generated/image.jpg') {
          request.response.add([0xff, 0xd8, 0xff, 0x01]);
        } else {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'data': [
                {'url': '$baseUrl/generated/image.jpg'},
              ],
            }),
          );
        }
        await request.response.close();
      });

      final bytes = await RoutmyImageProvider(baseUrl: baseUrl).generate(
        apiKey: 'test-key',
        model: 'bytedance/seedream-5.0-pro',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '1K',
        quality: 'auto',
      );

      expect(bytes, [0xff, 0xd8, 0xff, 0x01]);
      expect(requests, [
        'POST /v1/images/generations',
        'GET /generated/image.jpg',
      ]);
    });

    test('identifies a failed URL download as the error phase', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final baseUrl = 'http://${server.address.host}:${server.port}';
      server.listen((request) async {
        await request.drain<void>();
        if (request.uri.path == '/generated/image.png') {
          request.response.statusCode = HttpStatus.methodNotAllowed;
        } else {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'data': [
                {'url': '$baseUrl/generated/image.png'},
              ],
            }),
          );
        }
        await request.response.close();
      });

      final future = RoutmyImageProvider(baseUrl: baseUrl).generate(
        apiKey: 'test-key',
        model: 'bytedance/seedream-5.0-pro',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '1K',
        quality: 'auto',
      );

      await expectLater(
        future,
        throwsA(
          predicate(
            (error) =>
                error.toString().contains('image download failed') &&
                error.toString().contains('HTTP 405'),
          ),
        ),
      );
    });

    test(
      'accepts completed task metadata when data contains an image',
      () async {
        final fixture = await createProvider({
          'id': 'task-complete-123',
          'status': 'completed',
          'data': [
            {'url': 'data:image/png;base64,AQID'},
          ],
        });

        final bytes = await fixture.provider.generate(
          apiKey: 'test-key',
          model: 'bytedance/seedream-5.0-pro',
          prompt: 'test prompt',
          aspectRatio: '1:1',
          imageSize: '2K',
          quality: 'standard',
        );
        await fixture.request;

        expect(bytes, [1, 2, 3]);
      },
    );

    test('decodes a data URI in b64_json', () async {
      final fixture = await createProvider({
        'data': [
          {'b64_json': 'data:image/png;base64,AQID'},
        ],
      });

      final bytes = await fixture.provider.generate(
        apiKey: 'test-key',
        model: 'bytedance/seedream-5.0-pro',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '1K',
        quality: 'standard',
      );
      await fixture.request;

      expect(bytes, [1, 2, 3]);
    });

    test(
      'reports a top-level asynchronous task without leaking fields',
      () async {
        final fixture = await createProvider({
          'id': 'task-top-level-123',
          'object': 'image.generation.task',
          'status': 'pending',
          'prompt': 'secret prompt',
        });

        final future = fixture.provider.generate(
          apiKey: 'test-key',
          model: 'bytedance/seedream-5.0-pro',
          prompt: 'test prompt',
          aspectRatio: '1:1',
          imageSize: '1K',
          quality: 'standard',
        );

        await expectLater(
          future,
          throwsA(
            predicate((error) {
              final message = error.toString();
              return message.contains('asynchronous image task') &&
                  message.contains('status=pending') &&
                  message.contains('id=task-top-level-123') &&
                  !message.contains('secret prompt');
            }),
          ),
        );
        await fixture.request;
      },
    );

    test('reports a data-item asynchronous task with task_id', () async {
      final fixture = await createProvider({
        'code': 200,
        'data': [
          {
            'status': 'submitted',
            'task_id': 'task-data-item-456',
            'b64_payload': 'must-not-leak',
          },
        ],
      });

      final future = fixture.provider.generate(
        apiKey: 'test-key',
        model: 'bytedance/seedream-5.0-pro',
        prompt: 'test prompt',
        aspectRatio: '1:1',
        imageSize: '2K',
        quality: 'standard',
      );

      await expectLater(
        future,
        throwsA(
          predicate((error) {
            final message = error.toString();
            return message.contains('status=submitted') &&
                message.contains('id=task-data-item-456') &&
                message.contains('no polling endpoint is documented') &&
                !message.contains('must-not-leak');
          }),
        ),
      );
      await fixture.request;
    });
  });
}
