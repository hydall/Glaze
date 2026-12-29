import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/llm_request_capture.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_dispatcher.dart';
import 'package:glaze_flutter/features/image_gen/services/image_seed.dart';

class _Requests implements LlmRequestCaptureSink {
  final seeds = <Object?>[];

  @override
  void record(LlmRequestCaptureEvent event) => seeds.add(event.request['seed']);
}

// Apart from the widget tests: their binding answers every request with 400.
void main() {
  /// Draws twice with [seed]: the seeds the inspector shows and those sent.
  Future<(List<Object?>, List<Object?>)> drawTwice(int seed) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sink = _Requests();
    LlmRequestCapture.sink = sink;
    addTearDown(() async {
      LlmRequestCapture.sink = null;
      await server.close(force: true);
    });
    final sent = <Object?>[];
    server.listen((request) async {
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      sent.add(body['seed']);
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'images': ['iVBORw0KGgo='],
          }),
        );
      await request.response.close();
    });
    for (var i = 0; i < 2; i++) {
      await const ImageGenDispatcher().generate(
        settings: ImageGenSettings(
          apiType: ImageGenApiType.a1111,
          a1111: A1111ImageSettings(
            endpoint: 'http://127.0.0.1:${server.port}',
            seed: seed,
          ),
        ),
        prompt: 'a cat',
        references: const [],
        llmEndpoint: '',
        llmApiKey: '',
      );
    }
    return (sink.seeds, sent);
  }

  test('the inspector shows the random seed that was sent', () async {
    final (shown, sent) = await drawTwice(randomImageSeed);
    expect(shown, sent);
    expect(sent, everyElement(greaterThanOrEqualTo(0)));
    expect(sent.first, isNot(sent.last));
  });

  test('a chosen seed is sent as it is', () async {
    final (shown, sent) = await drawTwice(42);
    expect(shown, [42, 42]);
    expect(sent, [42, 42]);
  });

  test('AniworldAI draws one for a NovelAI model', () {
    const settings = ImageGenSettings(customModel: 'nai-v5-medium-image');
    const url = 'https://novelai.api.aniworldai.org/v1';
    expect(
      imageSeedOf(
        withDrawnSeed(settings, chatEndpoint: url),
        chatEndpoint: url,
      ),
      greaterThanOrEqualTo(0),
    );
    expect(imageSeedOf(settings, chatEndpoint: 'https://a.example'), isNull);
  });

  test('every service with a seed draws one, the others have none', () {
    for (final type in ImageGenApiType.values) {
      final seed = imageSeedOf(withDrawnSeed(ImageGenSettings(apiType: type)));
      final takesSeed = const {
        ImageGenApiType.novelai,
        ImageGenApiType.a1111,
        ImageGenApiType.comfyui,
      }.contains(type);
      expect(
        seed,
        takesSeed ? greaterThanOrEqualTo(0) : isNull,
        reason: type.name,
      );
    }
  });
}
