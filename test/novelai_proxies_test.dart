import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_capabilities.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/ddt_novelai_image_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_connection_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_prompt_builder.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_image_provider.dart';

const _png = 'data:image/png;base64,iVBORw0KGgo=';

void main() {
  final bodies = <Map<String, dynamic>>[];
  final paths = <String>[];

  Future<String> serve(Object answer) async {
    bodies.clear();
    paths.clear();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      paths.add(request.uri.path);
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) bodies.add(jsonDecode(raw) as Map<String, dynamic>);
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

    test('the negative goes only to a service that takes it', () {
      const settings = ImageGenSettings(
        styles: [ImageStyle(id: 's', name: 's', negativePrompt: 'blurry')],
        activeStyleId: 's',
      );
      String negative(String url, String model) =>
          openAiNegativePrompt(settings, url, model);
      const aniworld = 'https://novelai.api.aniworldai.org/v1';
      expect(negative(aniworld, 'nai-v5-medium-image'), 'blurry');
      expect(negative(aniworld, 'qwen-image-2.1'), '');
      expect(negative('https://api.openai.com/v1', 'nai-v5'), '');
    });
  });
}
