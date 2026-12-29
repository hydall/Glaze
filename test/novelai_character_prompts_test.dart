import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

/// What a NovelAI request says about the people in the picture.
void main() {
  Future<Map<String, dynamic>> send(
    String prompt, {
    String model = 'nai-diffusion-4-5-full',
    bool sendCharacter = true,
    bool quality = false,
    Set<String> describedPeople = const {},
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    late Map<String, dynamic> body;
    server.listen((request) async {
      body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      request.response
        ..headers.contentType = ContentType('image', 'png')
        ..add(base64Decode(_png));
      await request.response.close();
    });
    await ImageGenService(
      ImageStorageService(Directory.systemTemp.path),
    ).generateImage(
      settings: ImageGenSettings(
        enabled: true,
        apiType: ImageGenApiType.novelai,
        sendCharAvatar: sendCharacter,
        sendUserAvatar: sendCharacter,
        charAppearanceSource: CharacterAppearanceSource.description,
        novelai: NovelAIImageSettings(
          apiKey: 'k',
          endpoint: 'http://127.0.0.1:${server.port}',
          model: model,
          qualityToggle: quality,
        ),
        references: const [
          ReferenceImage(name: 'Bob', imageData: '', description: 'grey coat'),
        ],
      ),
      prompt: prompt,
      describedPeople: describedPeople,
      llmEndpoint: '',
      llmApiKey: '',
      llmModel: '',
      character: const Character(
        id: 'c',
        name: 'Alice',
        appearance: 'red hair',
      ),
      persona: const Persona(id: 'p', name: 'Bob'),
    );
    return body;
  }

  Map<String, dynamic> parameters(Map<String, dynamic> body) =>
      body['parameters'] as Map<String, dynamic>;
  Map<String, dynamic> caption(Map<String, dynamic> body, String key) =>
      (parameters(body)[key] as Map)['caption'] as Map<String, dynamic>;
  List<Object?> people(Map<String, dynamic> body) => [
    for (final it in caption(body, 'v4_prompt')['char_captions'] as List)
      (it as Map)['char_caption'],
  ];

  test('the character and the persona travel apart from the scene', () async {
    final body = await send('1girl, 1boy, park');
    expect(body['input'], '1girl, 1boy, park');
    expect(caption(body, 'v4_prompt')['base_caption'], '1girl, 1boy, park');
    expect(people(body), ['red hair', 'grey coat']);
    expect(
      [
        for (final it in parameters(body)['characterPrompts'] as List)
          (it as Map)['prompt'],
      ],
      ['red hair', 'grey coat'],
    );
    // One negative entry per character.
    expect(caption(body, 'v4_negative_prompt')['char_captions'], hasLength(2));
  });

  test('characters written by the model work without the setting', () async {
    final body = await send(
      '2girls, park | red dress | Text: "Hi"',
      sendCharacter: false,
      quality: true,
    );
    // Quality tags stay in the scene, minus the one against drawn text.
    expect(
      caption(body, 'v4_prompt')['base_caption'],
      '2girls, park, very aesthetic, masterpiece',
    );
    expect(people(body), ['red dress', 'Text: "Hi"']);
  });

  test('someone the prompt describes is not described again', () async {
    final body = await send(
      '1girl, 1boy, park | girl, Alice, copper hair, green eyes | boy, Bob',
    );
    expect(people(body), [
      'girl, Alice, copper hair, green eyes',
      'boy, Bob, grey coat',
    ]);
  });

  test('a prompt written with the saved looks goes out as it is', () async {
    const prompt = '1girl, 1boy, park, the girl has red hair, the boy a coat';
    final body = await send(prompt, describedPeople: {'char:c', 'persona:p'});
    expect(body['input'], prompt);
    expect(people(body), isEmpty);
  });

  test('a scene with one person gets no second one', () async {
    final body = await send('1girl, solo, park');
    expect(people(body), isEmpty);
    expect(body['input'], '1girl, solo, park, red hair, grey coat');
  });

  test('V3 has no character prompts and keeps the text', () async {
    final body = await send('a | b', model: 'nai-diffusion-3');
    expect(parameters(body)['characterPrompts'], isEmpty);
    expect(body['input'], startsWith('a | b'));
    expect(body['input'], contains('red hair'));
  });
}
