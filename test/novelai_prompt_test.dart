import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_capabilities.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/novelai_prompt.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';

/// NovelAI draws everything after `Text:` as letters, so appearance and
/// quality tags appended behind a speech line ended up written on the image.
void main() {
  group('addNovelAITags', () {
    test('appends to a prompt without drawn text', () {
      expect(addNovelAITags('a cat', 'red hair'), 'a cat, red hair');
      expect(addNovelAITags('a cat, ', 'red hair'), 'a cat, red hair');
      expect(addNovelAITags('', 'red hair'), 'red hair');
      expect(addNovelAITags('a cat', '  '), 'a cat');
    });

    test('keeps the drawn line last', () {
      expect(
        addNovelAITags('1girl, speech bubble, Text: Hi, bunny?', 'red hair'),
        '1girl, speech bubble, red hair, Text: Hi, bunny?',
      );
      expect(
        addNovelAITags('1girl\nText: Hi\nText: Bye', 'red hair'),
        '1girl, red hair\nText: Hi\nText: Bye',
      );
      expect(addNovelAITags('Text: Hi', 'red hair'), 'red hair Text: Hi');
    });

    test('stays out of character sections that speak', () {
      expect(
        addNovelAITags('library | girl, Text: Hi | boy', 'masterpiece'),
        'library, masterpiece | girl, Text: Hi | boy',
      );
    });

    test('a word ending in "text" is not a drawn line', () {
      expect(hasDrawnText('context: a library'), isFalse);
    });
  });

  test('quality tags go before the line, without "no text"', () {
    const model = 'nai-diffusion-4-5-full';
    final tags = NovelAIConstants.qualityTagsFor(model);
    expect(tags, contains('no text'));
    expect(NovelAIConstants.applyQualityTags('a cat', model), 'a cat, $tags');

    final prompt = NovelAIConstants.applyQualityTags('a cat, Text: Hi', model);
    expect(prompt, endsWith(', Text: Hi'));
    expect(prompt, contains('masterpiece'));
    expect(prompt, isNot(contains('no text')));
  });

  test('NovelAI models are recognized behind other services', () {
    for (final id in [
      'novelai',
      'NovelAI-v4',
      'nai-diffusion-4-5-full',
      'novelai/nai-diffusion-4-5-full',
    ]) {
      expect(isNovelAIModelId(id), isTrue, reason: id);
    }
    for (final id in ['', 'novelaigrok', 'openai/gpt-image-2', 'grok']) {
      expect(isNovelAIModelId(id), isFalse, reason: id);
    }

    const resold = ImageGenSettings(
      apiType: ImageGenApiType.routmy,
      routmyModel: 'novelai/nai-diffusion-4-5-full',
    );
    expect(providerReadsReferenceText(resold), isFalse);
    expect(providerTakesPlainAppearanceText(resold), isTrue);
  });

  group('request', () {
    Future<Map<String, dynamic>> sent(
      ImageGenSettings Function(String url) build,
    ) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      Map<String, dynamic>? body;
      server.listen((request) async {
        body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response.statusCode = 400;
        await request.response.close();
      });
      try {
        await ImageGenService(
          ImageStorageService(Directory.systemTemp.path),
        ).generateImage(
          settings: build('http://127.0.0.1:${server.port}'),
          prompt: 'library, speech bubble, Text: Hi, bunny?',
          tagStyle: 'oil painting',
          llmEndpoint: '',
          llmApiKey: '',
          llmModel: '',
          character: const Character(
            id: 'c',
            name: 'Alice',
            appearance: '1boy, blonde hair',
          ),
        );
      } catch (_) {}
      return body!;
    }

    test('NovelAI gets the appearance and quality before the line', () async {
      final body = await sent(
        (url) => ImageGenSettings(
          enabled: true,
          apiType: ImageGenApiType.novelai,
          sendCharAvatar: true,
          charAppearanceSource: CharacterAppearanceSource.description,
          novelai: NovelAIImageSettings(
            endpoint: url,
            apiKey: 'key',
            model: 'nai-diffusion-4-5-full',
          ),
        ),
      );
      final input = body['input'] as String;
      expect(input, endsWith('Text: Hi, bunny?'));
      expect(input, contains('speech bubble, 1boy, blonde hair, '));
      expect(input, contains('masterpiece'));
    });

    test('a resold NovelAI model gets no headings or wrappers', () async {
      final body = await sent(
        (url) => ImageGenSettings(
          enabled: true,
          apiType: ImageGenApiType.openai,
          useSameEndpoint: false,
          customEndpoint: url,
          customApiKey: 'key',
          customModel: 'nai-diffusion-4-5-full',
          sendCharAvatar: true,
          charAppearanceSource: CharacterAppearanceSource.description,
        ),
      );
      final prompt = body['prompt'] as String;
      expect(prompt, endsWith('Text: Hi, bunny?'));
      expect(prompt, contains('speech bubble, 1boy, blonde hair'));
      expect(prompt, isNot(contains('Character descriptions')));
      expect(prompt, isNot(contains('[STYLE')));
    });
  });
}
