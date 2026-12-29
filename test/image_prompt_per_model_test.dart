import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/anime_tag_prompt.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_capabilities.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_prompt_builder.dart';

const _style = ImageStyle(
  id: 's',
  name: 's',
  value: '1.2::ink::, muted colors',
  negativePrompt: '1.5::glasses::, hat, Hat',
);

ImageGenSettings _settings(
  String model, {
  String endpoint = 'https://proxy.example/v1',
  ImageStyle style = _style,
}) => ImageGenSettings(
  enabled: true,
  useSameEndpoint: false,
  customEndpoint: endpoint,
  customModel: model,
  styles: [style],
  activeStyleId: 's',
);

void main() {
  final bodies = <Map<String, dynamic>>[];

  /// Draws through a server that refuses a request for the reason [refuses]
  /// gives, if any.
  Future<void> draw(
    String model,
    String prompt, {
    String? aspect,
    ImageStyle style = _style,
    String? Function(Map<String, dynamic> body)? refuses,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    bodies.clear();
    server.listen((request) async {
      final body =
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
      bodies.add(body);
      final reason = refuses?.call(body);
      request.response
        ..statusCode = reason == null ? 200 : 400
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'error': ?reason,
            'data': [
              {'b64_json': 'iVBORw0KGgo='},
            ],
          }),
        );
      await request.response.close();
    });
    await ImageGenService(
      ImageStorageService(Directory.systemTemp.path),
    ).generateImage(
      settings: _settings(
        model,
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        style: style,
      ),
      prompt: prompt,
      llmEndpoint: '',
      llmApiKey: '',
      llmModel: '',
      instructionAspectRatio: aspect,
    );
  }

  group('a model that reads words', () {
    test('is told in the prompt what to avoid', () async {
      await draw('gpt-image-2', 'A cafe.');
      expect(
        bodies.single['prompt'],
        '[STYLE: 1.2::ink::, muted colors]\n\nA cafe.\n\nAvoid: glasses, hat',
      );
      expect(bodies.single, isNot(contains('negative_prompt')));
    });

    test('hears it before the scene when the scene ends in lettering', () {
      final prompt = buildFinalGenerationPrompt(
        prompt: 'A cafe. She says "Hi"',
        tagStyle: null,
        settings: _settings('gpt-image-2'),
      );
      expect(prompt, startsWith('Avoid: glasses, hat\n\n'));
      expect(prompt, endsWith('"Hi"'));
    });

    test('gets no line when there is nothing to avoid', () {
      expect(negativePromptLine(const ImageGenSettings()), isEmpty);
      expect(negativePromptLine(_settings('nai-diffusion-5-full')), isEmpty);
      expect(negativePromptLine(_settings('animagine-xl-4')), isEmpty);
      expect(
        negativePromptLine(
          _settings('').copyWith(apiType: ImageGenApiType.comfyui),
        ),
        isEmpty,
      );
    });
  });

  group('the aspect ratio of a tag', () {
    test('has an exact size for every model without fixed ones', () {
      String? size(String ratio, String model) =>
          imageSizeForAspect(ratio, model)?.size;
      for (final model in ['gpt-image-2', 'gemini-nano-banana-3', 'flux-3']) {
        expect(size('3:4', model), '1152x1536');
        expect(size('9:16', model), '864x1536');
      }
      expect(size('3:4', 'gpt-image-1.5'), '1024x1536');
      expect(size('9:16', 'dall-e-3'), '1024x1792');
      expect(size('3:4', 'animagine-xl-4'), '896x1152');
      expect(size('21:9', 'gpt-image-2'), isNull);
    });

    test('falls back to a fixed size once a service refuses it', () async {
      String? refuses(Map<String, dynamic> body) =>
          body['size'] == '1152x1536' ? 'Invalid size' : null;
      await draw('flux-3', 'A cafe.', aspect: '3:4', refuses: refuses);
      expect(bodies.map((body) => body['size']), ['1152x1536', '1024x1536']);
    });

    test('is not asked twice for a refused prompt', () async {
      await expectLater(
        draw(
          'flux-4',
          'A cafe.',
          aspect: '3:4',
          refuses: (_) => 'Blocked by the content policy',
        ),
        throwsA(isA<DioException>()),
      );
      expect(bodies, hasLength(1));
    });

    test('leaves the configured size without one', () async {
      await draw('flux-3', 'A cafe.');
      expect(bodies.single['size'], '1024x1024');
    });
  });

  group('an anime checkpoint', () {
    test('gets plain tags in its order, quality tags and a negative', () async {
      await draw(
        'animagine-xl-4',
        '1girl, solo, {{red hair}} | girl, source#hug, cafe',
        aspect: '9:16',
      );
      final body = bodies.single;
      expect(
        body['prompt'],
        '1girl, solo, ink, muted colors, red hair, girl, hug, cafe, '
        'masterpiece, high score, great score, absurdres',
      );
      expect(body['negative_prompt'], startsWith('glasses, hat, lowres'));
      expect(body['negative_prompt'], contains('low score'));
      expect(body['size'], '768x1344');
    });

    test('unwraps the style of the tag when none is chosen', () {
      expect(
        buildFinalGenerationPrompt(
          prompt: '[STYLE: oil painting] cafe',
          tagStyle: null,
          settings: const ImageGenSettings(customModel: 'illustrious-xl'),
        ),
        'oil painting, cafe',
      );
    });

    test('does not ban the frames a comic page asks for', () {
      final settings = _settings('illustrious-xl').copyWith(
        styles: const [
          ImageStyle(
            id: 's',
            name: 'Style',
            negativePrompt: 'multiple views, bad feet',
          ),
        ],
        activeStyleId: 's',
      );
      String negative(String prompt) =>
          animeTagRequest(settings, prompt).negative;

      expect(negative('1boy, solo'), contains('multiple views'));
      expect(negative('1boy, comic'), isNot(contains('multiple views')));
      expect(negative('1boy, comic'), contains('bad feet'));
    });

    test('keeps quality tags the prompt already has', () {
      final request = animeTagRequest(
        _settings('pony-v6'),
        'score_9, 1girl, speech bubble, hat',
      );
      expect(request.prompt, 'score_9, 1girl, speech bubble, hat');
      final negative = request.negative.split(', ');
      expect(negative, contains('score_4'));
      // Asked for in the prompt, or needed for the bubble.
      expect(negative, isNot(contains('hat')));
      expect(negative, isNot(contains('text')));
    });

    test('is drawn without the negative of Glaze if that is refused', () async {
      await draw(
        'pony-v6',
        '1girl',
        style: const ImageStyle(id: 's', name: 's', value: 'ink'),
        refuses: (body) => body.containsKey('negative_prompt')
            ? 'Unknown field negative_prompt'
            : null,
      );
      expect(bodies.last, isNot(contains('negative_prompt')));
      expect(
        bodies.last['prompt'],
        'score_9, score_8_up, score_7_up, 1girl, ink',
      );
    });

    test('is asked once when the prompt itself is refused', () async {
      await expectLater(
        draw(
          'pony-v6',
          '1girl',
          aspect: '3:4',
          style: const ImageStyle(id: 's', name: 's', value: 'ink'),
          refuses: (_) => 'Blocked by the content policy',
        ),
        throwsA(isA<DioException>()),
      );
      expect(bodies, hasLength(1));
    });

    test('takes no references and no prose about them', () {
      final settings = _settings('noobai-xl');
      expect(providerMaxReferences(settings), 0);
      expect(providerReadsReferenceText(settings), isFalse);
      expect(providerTakesPlainAppearanceText(settings), isTrue);
    });
  });
}
