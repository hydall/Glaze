import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_people.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_reference_collector.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_account.dart';

const _character = Character(id: 'c', name: 'Alice', appearance: 'red hair');
const _persona = Persona(id: 'p', name: 'Bob');

ImagePerson _alice({
  ImagePersonMode? mode,
  bool avatar = true,
  List<String> pictures = const [],
}) => ImagePerson(
  id: characterPersonId('c'),
  mode: mode,
  avatar: avatar,
  pictures: pictures,
);

ImagePerson _bob(ImagePersonMode? mode, [String appearance = '']) =>
    ImagePerson(id: personaPersonId('p'), mode: mode, appearance: appearance);

void main() {
  test('people and the scope of an entry survive saving', () {
    final saved = ImageGenSettings(
      people: [
        _alice(mode: ImagePersonMode.image, avatar: false, pictures: ['a.png']),
        _bob(null, 'grey coat'),
      ],
      references: const [
        ReferenceImage(name: 'Leo', imageData: 'x', charId: 'c'),
      ],
    );
    final loaded = ImageGenSettingsCodec.fromJson(
      jsonDecode(jsonEncode(ImageGenSettingsCodec.toJson(saved)))
          as Map<String, dynamic>,
    );
    expect(loaded.people, saved.people);
    expect(loaded.references, saved.references);
  });

  test('the shared switches decide for whoever has no choice of their own', () {
    const shared = ImageGenSettings(sendCharAvatar: true, sendUserAvatar: true);
    expect(shared.characterMode('c', takesImages: true), ImagePersonMode.image);
    expect(shared.personaMode('p', takesImages: true), ImagePersonMode.image);
    // Text stands in for pictures a model does not take.
    expect(shared.characterMode('c', takesImages: false), ImagePersonMode.text);

    final own = shared.withPerson(_alice(mode: ImagePersonMode.off));
    expect(own.characterMode('c', takesImages: true), ImagePersonMode.off);
    expect(own.characterMode('d', takesImages: true), ImagePersonMode.image);
  });

  group('pictures', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('people'));
    tearDown(() => dir.deleteSync(recursive: true));

    String picture(String name) {
      final file = File('${dir.path}/$name.png')..writeAsStringSync(name);
      return file.path;
    }

    Future<List<String>> collect(
      ImageGenSettings settings, {
      String prompt = 'a walk',
      String id = 'c',
    }) async {
      final refs = await const ImageReferenceCollector().collect(
        settings: settings.copyWith(apiType: ImageGenApiType.gemini),
        prompt: prompt,
        character: Character(
          id: id,
          name: 'Alice',
          avatarPath: picture('avatar'),
        ),
        persona: _persona.copyWith(avatarPath: picture('user')),
      );
      return [
        for (final ref in refs)
          '${ref['source']}:${utf8.decode(base64Decode(ref['image']!))}',
      ];
    }

    test('go with the person, the avatar only when it is on', () async {
      final pictures = [picture('front'), picture('side')];
      final settings = ImageGenSettings(
        people: [
          _alice(mode: ImagePersonMode.image, pictures: pictures),
          _bob(ImagePersonMode.image),
        ],
      );
      expect(await collect(settings), [
        'char:avatar',
        'char:front',
        'char:side',
        'user:user',
      ]);
      expect(
        await collect(
          settings.withPerson(
            _alice(
              mode: ImagePersonMode.image,
              avatar: false,
              pictures: pictures,
            ),
          ),
        ),
        ['char:front', 'char:side', 'user:user'],
      );
      // Another character has none of it.
      expect(await collect(settings, id: 'd'), ['user:user']);
    });

    test('a library entry stays with its character', () async {
      final settings = ImageGenSettings(
        references: [
          ReferenceImage(
            name: 'Leo',
            imageData: base64Encode(utf8.encode('leo')),
            charId: 'c',
          ),
        ],
      );
      expect(await collect(settings, prompt: 'Leo'), ['additional:leo']);
      expect(await collect(settings, prompt: 'Leo', id: 'd'), isEmpty);
    });

    test('count towards the Anlas cost', () {
      final settings = ImageGenSettings(
        apiType: ImageGenApiType.novelai,
        novelai: const NovelAIImageSettings(
          model: 'nai-diffusion-4-5-full',
          sendReferences: true,
        ),
        people: [
          _alice(mode: ImagePersonMode.image, pictures: ['a', 'b']),
        ],
      );
      expect(
        NovelAIAnlasCost.estimate(settings, charId: 'c').referencesAlways,
        3,
      );
      expect(NovelAIAnlasCost.estimate(settings).referencesAlways, 0);
    });
  });

  group('text', () {
    Future<String> promptFor(List<ImagePerson> people) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      late String prompt;
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        prompt = (jsonDecode(body) as Map)['prompt'] as String;
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'images': ['iVBORw0KGgo='],
            }),
          );
        await request.response.close();
      });
      await ImageGenService(
        ImageStorageService(Directory.systemTemp.path),
      ).generateImage(
        settings: ImageGenSettings(
          enabled: true,
          apiType: ImageGenApiType.a1111,
          a1111: A1111ImageSettings(
            endpoint: 'http://127.0.0.1:${server.port}',
          ),
          people: people,
        ),
        prompt: 'a walk',
        llmEndpoint: '',
        llmApiKey: '',
        llmModel: '',
        character: _character,
        persona: _persona,
      );
      return prompt;
    }

    test('each person is on their own', () async {
      final both = await promptFor([
        _alice(mode: ImagePersonMode.text),
        _bob(ImagePersonMode.text, 'grey coat'),
      ]);
      expect(both, contains('- Alice: red hair'));
      expect(both, contains('- Bob: grey coat'));

      final persona = await promptFor([
        _bob(ImagePersonMode.text, 'grey coat'),
      ]);
      expect(persona, contains('- Bob: grey coat'));
      expect(persona, isNot(contains('red hair')));
    });
  });
}
