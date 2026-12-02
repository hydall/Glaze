import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/backup/backup_secrets.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_connection_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_dispatcher.dart';

typedef _Request = ({
  String method,
  String path,
  String? bearer,
  String? googleKey,
  Map<String, dynamic>? body,
});

Future<(String, List<_Request>)> _startServer(
  Map<String, dynamic> generatedImage,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final received = <_Request>[];
  server.listen((request) async {
    final raw = await utf8.decoder.bind(request).join();
    received.add((
      method: request.method,
      path: request.uri.path,
      bearer: request.headers.value(HttpHeaders.authorizationHeader),
      googleKey: request.headers.value('x-goog-api-key'),
      body: raw.isEmpty ? null : jsonDecode(raw) as Map<String, dynamic>,
    ));
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode(request.method == 'POST' ? generatedImage : {}),
    );
    await request.response.close();
  });
  return ('http://${server.address.address}:${server.port}/proxy', received);
}

const _openAiImage = {
  'data': [
    {'b64_json': 'cG5n'},
  ],
};

const _geminiImage = {
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': 'Here is the image.'},
          {
            'inlineData': {'mimeType': 'image/png', 'data': 'cG5n'},
          },
        ],
      },
    },
  ],
};

const _chatEndpoint = 'http://127.0.0.1:1/v1/chat/completions';
const _chatKey = 'chat-token';
const _prompt = 'A small cat by the window';

Future<void> _checkConnection(ImageGenSettings settings) {
  final service = ImageGenConnectionService();
  addTearDown(service.dispose);
  return service.checkConnection(
    settings: settings,
    llmEndpoint: _chatEndpoint,
    llmApiKey: _chatKey,
  );
}

Future<List<int>> _generate(ImageGenSettings settings) =>
    const ImageGenDispatcher().generate(
      settings: settings,
      prompt: _prompt,
      references: const [],
      llmEndpoint: _chatEndpoint,
      llmApiKey: _chatKey,
    );

void main() {
  test('checks and generates via the custom OpenAI connection', () async {
    final (base, requests) = await _startServer(_openAiImage);
    final settings = ImageGenSettings(
      apiType: ImageGenApiType.custom,
      compatibleProtocol: CustomImageProtocol.openai,
      compatibleEndpoint: '$base/v1/images/generations',
      compatibleApiKey: 'image-token',
      compatibleModel: 'custom-drawing-model',
      openaiSize: '1536x1024',
    );

    await _checkConnection(settings);
    final image = await _generate(settings);

    expect(requests.map((request) => (request.method, request.path)), [
      ('GET', '/proxy/v1/models'),
      ('POST', '/proxy/v1/images/generations'),
    ]);
    expect(requests.map((request) => request.bearer), [
      'Bearer image-token',
      'Bearer image-token',
    ]);
    expect(requests.map((request) => request.googleKey), [null, null]);
    expect(requests.last.body, containsPair('model', 'custom-drawing-model'));
    expect(requests.last.body, containsPair('size', '1536x1024'));
    expect(requests.last.body, containsPair('prompt', _prompt));
    expect(image, utf8.encode('png'));
  });

  test('checks and generates via the custom Gemini connection', () async {
    final (base, requests) = await _startServer(_geminiImage);
    final settings = ImageGenSettings(
      apiType: ImageGenApiType.custom,
      compatibleProtocol: CustomImageProtocol.gemini,
      compatibleEndpoint: '$base/v1beta/models/old-model:generateContent',
      compatibleApiKey: 'gemini-token',
      compatibleModel: 'custom-gemini',
      geminiAspectRatio: '16:9',
    );

    await _checkConnection(settings);
    final image = await _generate(settings);

    expect(requests.map((request) => (request.method, request.path)), [
      ('GET', '/proxy/v1beta/models'),
      ('POST', '/proxy/v1beta/models/custom-gemini:generateContent'),
    ]);
    expect(requests.map((request) => request.googleKey), [
      'gemini-token',
      'gemini-token',
    ]);
    expect(requests.map((request) => request.bearer), [null, null]);
    expect(requests.last.body?['contents'], [
      {
        'role': 'user',
        'parts': [
          {'text': _prompt},
        ],
      },
    ]);
    final config = requests.last.body?['generationConfig'] as Map;
    expect(config['responseModalities'], contains('IMAGE'));
    expect(config['imageConfig'], containsPair('aspectRatio', '16:9'));
    expect(image, utf8.encode('png'));
  });

  test('allows a keyless endpoint without borrowing the chat key', () async {
    final (base, requests) = await _startServer(_openAiImage);
    final settings = ImageGenSettings(
      apiType: ImageGenApiType.custom,
      compatibleEndpoint: base,
      compatibleModel: 'custom-drawing-model',
    );

    await _checkConnection(settings);
    expect(await _generate(settings), utf8.encode('png'));

    expect(requests, hasLength(2));
    expect(requests.map((request) => request.bearer), [null, null]);
    expect(requests.map((request) => request.googleKey), [null, null]);
  });

  test('requires a custom model before sending an image request', () async {
    final (base, requests) = await _startServer(_openAiImage);

    await expectLater(
      _generate(
        ImageGenSettings(
          apiType: ImageGenApiType.custom,
          compatibleEndpoint: base,
          compatibleModel: '   ',
        ),
      ),
      throwsStateError,
    );
    expect(requests, isEmpty);
  });

  test('preserves the custom connection and redacts its key in backups', () {
    const settings = ImageGenSettings(
      apiType: ImageGenApiType.custom,
      compatibleProtocol: CustomImageProtocol.gemini,
      compatibleEndpoint: 'https://images.example.test/proxy',
      compatibleApiKey: 'custom-image-token',
      compatibleModel: 'custom-gemini',
      useSameEndpoint: false,
      customEndpoint: 'https://legacy.example.test/v1',
      customApiKey: 'legacy-token',
      customModel: 'legacy-model',
    );
    final encoded = jsonEncode(ImageGenSettingsCodec.toJson(settings));
    expect(
      ImageGenSettingsCodec.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      ),
      settings,
    );

    const preference = 'gz_imggen_settings';
    final stripped =
        BackupSecrets.stripPrefs({preference: encoded})[preference] as String;
    expect(
      ImageGenSettingsCodec.fromJson(
        jsonDecode(stripped) as Map<String, dynamic>,
      ),
      settings.copyWith(compatibleApiKey: '', customApiKey: ''),
    );
  });
}
