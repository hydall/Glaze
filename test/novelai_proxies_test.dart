import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_capabilities.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/resold_novelai.dart';
import 'package:glaze_flutter/features/image_gen/services/ddt_novelai_image_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_connection_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_image_provider.dart';

const _png = 'data:image/png;base64,iVBORw0KGgo=';

void main() {
  final bodies = <Map<String, dynamic>>[];
  final paths = <String>[];

  Future<String> serve(Object answer, {int status = 200}) async {
    bodies.clear();
    paths.clear();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      paths.add(request.uri.path);
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) bodies.add(jsonDecode(raw) as Map<String, dynamic>);
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(answer));
      await request.response.close();
    });
    return 'http://${server.address.host}:${server.port}';
  }

  Future<List<String>> models(List<String> ids) async {
    final address = await serve({
      'data': [
        for (final id in ids) {'id': id},
      ],
    });
    return ImageGenConnectionService().fetchOpenAiModels(
      settings: ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: '$address/v1',
      ),
      llmEndpoint: '',
      llmApiKey: '',
    );
  }

  group('model list', () {
    test('NovelAI models are image models', () async {
      expect(await models(['nai-diffusion-4-5-full', 'gpt-5', 'sora-2']), [
        'nai-diffusion-4-5-full',
      ]);
    });

    test('a list with no familiar name is shown whole', () async {
      expect(await models(['paint-pro', 'my-model', '']), [
        'paint-pro',
        'my-model',
      ]);
    });
  });

  group('DDT', () {
    test('is recognised by its address and a NovelAI model', () {
      const nai = 'nai-diffusion-5-full';
      bool handles(String url, String model) =>
          DdtNovelAIImageProvider.handles(url, model);
      expect(handles('https://api-eo.ddtnew.com/v1', nai), isTrue);
      expect(handles('ddtnew.com', nai), isTrue);
      expect(handles('https://api-eo.ddtnew.com/v1', 'gpt-image-1'), isFalse);
      expect(handles('https://notddtnew.com/v1', nai), isFalse);
      expect(handles('https://proxy.example/ddtnew.com', nai), isFalse);
    });

    for (final (name, content) in [
      ('a data link', _png),
      ('a data link in markdown', 'Done ![image]($_png)'),
    ]) {
      test('draws over chat and reads $name', () async {
        final address = await serve({
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        });
        final bytes = await DdtNovelAIImageProvider().generate(
          endpoint: '$address/v1',
          apiKey: 'k',
          model: 'nai-diffusion-4-5-full',
          prompt: 'park, 1girl, 1boy | girl, red hair | boy, smile',
          size: (832, 1216),
          negativePrompt: 'blurry',
        );
        expect(bytes, isNotEmpty);
        expect(paths, ['/v1/chat/completions']);
        expect(bodies.single, {
          'model': 'nai-diffusion-4-5-full',
          'stream': false,
          'size': '832x1216',
          'messages': [
            {
              'role': 'user',
              'content':
                  'park, 1girl, 1boy, girl, red hair, boy, smile\n'
                  'Negative prompt: blurry',
            },
          ],
        });
      });
    }

    test('downloads a linked picture', () async {
      final picture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => picture.close(force: true));
      picture.listen((request) async {
        request.response.add([1, 2, 3]);
        await request.response.close();
      });
      final address = await serve({
        'choices': [
          {
            'message': {
              'content':
                  '![image](http://${picture.address.host}:${picture.port}/a)',
            },
          },
        ],
      });
      final bytes = await DdtNovelAIImageProvider().generate(
        endpoint: address,
        apiKey: 'k',
        model: 'nai-diffusion-5-full',
        prompt: 'park',
        size: (832, 1216),
      );
      expect(bytes, [1, 2, 3]);
    });
  });

  test('a size past the limit becomes the preset of its shape', () {
    (int, int) size(String value) => NovelAIConstants.sizeWithinLimit(value);
    expect(size('1792x1024'), (1216, 832));
    expect(size('1024x1792'), (832, 1216));
    expect(size('1024x1024'), (1024, 1024));
    expect(size('2048x2048'), (1024, 1024));
    expect(size('640x960'), (640, 960));
    expect(size('auto'), (832, 1216));
  });

  test('a resold NovelAI model takes no references', () {
    int refs(String model) =>
        providerMaxReferences(ImageGenSettings(customModel: model));
    expect(refs('nai-v5-medium-image'), 0);
    expect(refs('gpt-image-1'), greaterThan(0));
  });

  test('V5 gets no noise schedule from another service', () async {
    final address = await serve({
      'images': [
        {'image': _png},
      ],
    });
    Future<Map<String, dynamic>> parameters(String model) async {
      bodies.clear();
      await NovelAIImageProvider().generate(
        settings: NovelAIImageSettings(
          apiKey: 'k',
          endpoint: address,
          model: model,
          varietyBoost: true,
        ),
        prompt: 'park',
      );
      return bodies.single['parameters'] as Map<String, dynamic>;
    }

    final v5 = await parameters('nai-diffusion-5-full');
    expect(v5, isNot(contains('noise_schedule')));
    expect(v5, isNot(contains('skip_cfg_above_sigma')));
    expect(
      await parameters('nai-diffusion-4-5-full'),
      allOf(contains('noise_schedule'), contains('skip_cfg_above_sigma')),
    );
    expect(NovelAIConstants.isOfficialEndpoint(''), isTrue);
    expect(
      NovelAIConstants.isOfficialEndpoint('https://image.novelai.net/'),
      isTrue,
    );
  });

  group('a NovelAI model under OpenAI', () {
    Future<String> promptFor(String prompt) async {
      final address = await serve({
        'data': [
          {'b64_json': 'iVBORw0KGgo='},
        ],
      });
      await ImageGenService(
        ImageStorageService(Directory.systemTemp.path),
      ).generateImage(
        settings: ImageGenSettings(
          enabled: true,
          useSameEndpoint: false,
          customEndpoint: address,
          customModel: 'nai-v5-medium-image',
          sendCharAvatar: true,
          charAppearanceSource: CharacterAppearanceSource.description,
        ),
        prompt: prompt,
        llmEndpoint: '',
        llmApiKey: '',
        llmModel: '',
        character: const Character(
          id: 'c',
          name: 'Alice',
          appearance: 'red hair',
        ),
      );
      return bodies.single['prompt'] as String;
    }

    test('puts the appearance into the part of its person', () async {
      expect(
        await promptFor('2girls, park | girl, Alice, Text: Hi | girl, Eve'),
        '2girls, park\n| girl, Alice, red hair\nText: Hi\n| girl, Eve',
      );
    });

    test('makes no parts of its own', () async {
      expect(await promptFor('2girls, park'), '2girls, park, red hair');
    });

    ResoldNovelAI at(String url, String model) => ResoldNovelAI.of(
      ImageGenSettings(
        useSameEndpoint: false,
        customEndpoint: url,
        customModel: model,
      ),
    )!;
    const aniworld = 'https://novelai.api.aniworldai.org/v1';
    const tuned = ImageGenSettings(
      resoldNovelAI: NaisteraGenerationSettings(
        steps: 10,
        scale: 5,
        cfgRescale: 0.3,
        sampler: 'k_euler',
        qualityTags: true,
      ),
      resoldNovelAINegative: 'hat',
      styles: [ImageStyle(id: 's', name: 's', negativePrompt: 'blurry')],
      activeStyleId: 's',
    );

    test('has settings only for a NovelAI model', () {
      expect(ResoldNovelAI.of(const ImageGenSettings()), isNull);
      expect(
        ResoldNovelAI.of(
          const ImageGenSettings(
            apiType: ImageGenApiType.routmy,
            routmyModel: 'novelai/nai-diffusion-4-5-full',
          ),
        )?.model,
        'nai-diffusion-4-5-full',
      );
    });

    test('sends what the model takes', () {
      final v45 = at('https://proxy.example/v1', 'nai-diffusion-4-5-full');
      final (prompt, fields) = v45.request(tuned, '1girl | red hair');
      expect(prompt, contains('masterpiece'));
      expect(prompt, endsWith('| red hair'));
      expect(fields, {
        'steps': 10,
        'sampler': 'k_euler',
        'scale': 5.0,
        'cfg_rescale': 0.3,
        'negative_prompt': 'hat, blurry',
      });

      final (_, medium) = at(
        aniworld,
        'nai-v5-medium-image',
      ).request(tuned, '1girl');
      expect(medium, {
        'scale': 5.0,
        'quality_tags': false,
        'negative_prompt': 'hat, blurry',
      });

      final (_, high) = at(
        aniworld,
        'nai-v5-full-high',
      ).request(tuned, '1girl');
      expect(high['steps'], 23);

      final ddt = at('https://api-eo.ddtnew.com/v1', 'nai-diffusion-5-full');
      expect(ddt.request(tuned, '1girl').$2, {
        'negative_prompt': 'hat, blurry',
      });
    });

    test('sends AniworldAI its own settings, to V5 only the seed', () {
      const settings = ImageGenSettings(
        resoldNovelAI: NaisteraGenerationSettings(
          seed: 42,
          noiseSchedule: 'exponential',
          varietyBoost: true,
        ),
      );
      Map<String, Object> sent(String url, String model) {
        final fields = at(url, model).request(settings, '1girl').$2;
        return {
          for (final key in ['seed', 'noise_schedule', 'variety_boost'])
            key: ?fields[key],
        };
      }

      expect(sent(aniworld, 'nai-v4.5-full-image'), {
        'seed': 42,
        'noise_schedule': 'exponential',
        'variety_boost': true,
      });
      expect(sent(aniworld, 'nai-v5-medium-image'), {'seed': 42});
      expect(
        sent('https://proxy.example/v1', 'nai-diffusion-4-5-full'),
        isEmpty,
      );
    });

    test('gives AniworldAI the people in their own field', () {
      final (prompt, fields) = at(
        aniworld,
        'nai-v5-medium-image',
      ).request(const ImageGenSettings(), '2girls | red hair | blue hair');
      expect(prompt, '2girls');
      expect(fields, {
        'quality_tags': false,
        'character_prompts': [
          {'prompt': 'red hair'},
          {'prompt': 'blue hair'},
        ],
      });
    });

    test('leaves the quality tags of AniworldAI to the user', () {
      final model = at(aniworld, 'nai-v5-medium-image');
      expect(
        model.request(tuned, '1girl, cafe').$1,
        '1girl, cafe, very aesthetic, masterpiece, no text',
      );
      // Someone speaks in a part that is sent apart from the scene.
      expect(
        model.request(tuned, '1girl, cafe | girl, Text: Hi').$1,
        '1girl, cafe, very aesthetic, masterpiece',
      );
      expect(
        model.request(const ImageGenSettings(), '1girl, cafe').$1,
        '1girl, cafe',
      );
    });

    test(
      'a refused style negative is left out, a chosen setting is not',
      () async {
        Future<int> tries(NaisteraGenerationSettings chosen) async {
          final address = await serve({'error': 'no'}, status: 400);
          await expectLater(
            ImageGenService(
              ImageStorageService(Directory.systemTemp.path),
            ).generateImage(
              settings: tuned.copyWith(
                enabled: true,
                useSameEndpoint: false,
                customEndpoint: address,
                customModel: 'nai-diffusion-4-5-full',
                resoldNovelAINegative: '',
                resoldNovelAI: chosen,
              ),
              prompt: '1girl',
              llmEndpoint: '',
              llmApiKey: '',
              llmModel: '',
            ),
            throwsA(anything),
          );
          return bodies.length;
        }

        expect(await tries(const NaisteraGenerationSettings()), 2);
        expect(bodies.last.containsKey('negative_prompt'), isFalse);
        expect(await tries(const NaisteraGenerationSettings(steps: 5)), 1);
      },
    );
  });
}
