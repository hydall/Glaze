import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_dispatcher.dart';

const _picture = 'cG5n';
const _edits = '/v1/images/edits';
const _chat = '/v1/chat/completions';
const _generations = '/v1/images/generations';

String _gemini(String model) => '/v1beta/models/$model:generateContent';

/// What a service answers at each path it has; 404 anywhere else.
typedef _Answer = (int, String) Function(String body);

_Answer _json(Object body, [int status = 200]) =>
    (_) => (status, jsonEncode(body));

final _images = _json({
  'data': [
    {'b64_json': _picture},
  ],
});

void main() {
  late HttpServer server;
  late Map<String, _Answer> answers;
  late List<(String, String)> asked;

  setUp(() async {
    answers = {};
    asked = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = Uri.decodeFull(request.uri.path);
      final body = await utf8.decoder.bind(request).join();
      asked.add((path, body));
      final (status, text) =
          answers[path]?.call(body) ?? (404, '{"error":"no such address"}');
      request.response
        ..statusCode = status
        ..headers.contentType = text.startsWith('<')
            ? ContentType.html
            : ContentType.json
        ..write(text);
      await request.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  // The loopback port differs between tests, so nothing is remembered from
  // the one before.
  Future<List<int>> draw(String model, {String? aspectRatio, int people = 1}) =>
      const ImageGenDispatcher().generate(
        settings: ImageGenSettings(
          apiType: ImageGenApiType.openai,
          useSameEndpoint: false,
          customEndpoint: 'http://127.0.0.1:${server.port}/v1',
          customApiKey: 'key',
          customModel: model,
        ),
        prompt: 'Zoe waves',
        references: [
          for (var i = 0; i < people; i++)
            const {
              'image': _picture,
              'mime': 'image/jpeg',
              'description': 'Zoe',
            },
        ],
        instructionAspectRatio: aspectRatio,
        llmEndpoint: '',
        llmApiKey: '',
      );

  List<String> paths() => [for (final (path, _) in asked) path];

  test('Gemini takes the pictures in its own format', () async {
    const model = 'nano-banana-3';
    answers[_gemini(model)] = _json({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'inlineData': {'data': _picture},
              },
            ],
          },
        },
      ],
    });
    expect(await draw(model, aspectRatio: '3:4'), utf8.encode('png'));
    final body = jsonDecode(asked.single.$2) as Map;
    expect(body['generationConfig']['imageConfig'], {'aspectRatio': '3:4'});
    final parts = body['contents'][0]['parts'] as List;
    // The prompt names who is on which picture, so no caption repeats it.
    expect(parts, [
      {
        'inlineData': {'mimeType': 'image/jpeg', 'data': _picture},
      },
      {'text': 'Zoe waves'},
    ]);
  });

  test('goes to the chat when there is no Gemini address', () async {
    const model = 'gemini-3-pro-image';
    answers[_chat] = _json({
      'choices': [
        {
          'message': {'content': '![image](data:image/png;base64,$_picture)'},
        },
      ],
    });
    expect(await draw(model), utf8.encode('png'));
    expect(paths(), [_gemini(model), _chat]);
    final body = jsonDecode(asked.last.$2) as Map;
    expect(body['modalities'], ['image', 'text']);

    // The way that worked is tried first from then on.
    asked.clear();
    await draw(model);
    expect(paths(), [_chat]);
  });

  test("a service's web page counts as no such address", () async {
    const model = 'gemini-3-pro-image';
    answers[_gemini(model)] = (_) => (200, '<html></html>');
    answers[_chat] = (_) => (200, '<html></html>');
    answers[_edits] = _images;
    expect(await draw(model), utf8.encode('png'));
    expect(paths(), [_gemini(model), _chat, _edits]);
  });

  test('another model starts with edits, generations come last', () async {
    answers[_generations] = _images;
    expect(await draw('seedream-5', people: 2), utf8.encode('png'));
    expect(paths(), [_edits, _chat, _generations]);
    final body = jsonDecode(asked.last.$2) as Map;
    expect(body['image'], hasLength(2));
    expect(body['image'][0], startsWith('data:image/'));
  });

  test('shows why the picture was refused, not a missing address', () async {
    answers[_chat] = _json({'error': 'no such model'}, 400);
    await expectLater(
      draw('gemini-3-pro-image'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.data['error'],
          'reason',
          'no such model',
        ),
      ),
    );
  });

  test('a prompt refused by moderation is not sent again', () async {
    answers[_edits] = _json({'error': 'Blocked by the content policy'}, 400);
    await expectLater(draw('gpt-image-2'), throwsA(isA<DioException>()));
    expect(paths(), [_edits]);
  });

  test('asks once when no other way would help', () async {
    for (final status in [402, 429, 503]) {
      asked.clear();
      answers[_edits] = _json({'error': 'no'}, status);
      await expectLater(draw('gpt-image-2'), throwsA(isA<DioException>()));
      expect(paths(), [_edits], reason: '$status');
    }
  });
}
