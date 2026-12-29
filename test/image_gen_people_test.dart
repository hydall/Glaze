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
  String tags = '',
}) => ImagePerson(
  id: characterPersonId('c'),
  mode: mode,
  avatar: avatar,
  pictures: pictures,
  tags: tags,
);

ImagePerson _bob(ImagePersonMode? mode, [String appearance = '']) =>
    ImagePerson(id: personaPersonId('p'), mode: mode, appearance: appearance);

void main() {
  test('people and the scope of an entry survive saving', () {
    final saved = ImageGenSettings(
      people: [
        _alice(
          mode: ImagePersonMode.both,
          avatar: false,
          pictures: ['a.png'],
          tags: '1girl',
        ).copyWith(lookForWords: ImageLook.tags, lookForTags: ImageLook.words),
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

    test('are at most three of a person and one of anyone else', () async {
      ReferenceImage entry(String name, String image) => ReferenceImage(
        name: name,
        imageData: base64Encode(utf8.encode(image)),
      );
      final settings = ImageGenSettings(
        people: [
          _alice(
            mode: ImagePersonMode.image,
            pictures: [for (var i = 1; i < 6; i++) picture('p$i')],
          ),
          _bob(ImagePersonMode.image),
        ],
        references: [
          entry('Alice', 'alice'),
          entry('Bob', 'bob'),
          entry('Leo', 'leo'),
          entry('Leo', 'leo2'),
        ],
      );
      expect(settings.picturesOf('char:c'), 3);
      expect(await collect(settings, prompt: 'Alice, Bob and Leo'), [
        'char:avatar',
        'char:p1',
        'char:p2',
        'user:user',
        'additional:bob',
        'additional:leo',
      ]);
    });

    test('a duplicate picture does not use up the limit', () async {
      ReferenceImage entry(String name, String image) => ReferenceImage(
        name: name,
        imageData: base64Encode(utf8.encode(image)),
      );
      final settings = ImageGenSettings(
        people: [_alice(mode: ImagePersonMode.image)],
        references: [
          entry('Alice', 'avatar'),
          entry('Alice', 'alice2'),
          entry('Alice', 'alice3'),
        ],
      );
      expect(await collect(settings, prompt: 'Alice'), [
        'char:avatar',
        'additional:alice2',
        'additional:alice3',
      ]);
    });

    test('a missing person picture does not use up the limit', () async {
      final settings = ImageGenSettings(
        people: [
          _alice(
            mode: ImagePersonMode.image,
            pictures: [picture('p1'), picture('p2'), picture('p3')],
          ),
        ],
      );
      final refs = await const ImageReferenceCollector().collect(
        settings: settings.copyWith(apiType: ImageGenApiType.gemini),
        prompt: 'a walk',
        character: Character(
          id: 'c',
          name: 'Alice',
          avatarPath: '${dir.path}/missing.png',
        ),
      );
      expect(
        [
          for (final ref in refs)
            '${ref['source']}:${utf8.decode(base64Decode(ref['image']!))}',
        ],
        ['char:p1', 'char:p2', 'char:p3'],
      );
    });

    test('library entries without a name are not taken for one', () async {
      final settings = ImageGenSettings(
        references: [
          for (final image in ['one', 'two'])
            ReferenceImage(
              name: '',
              matchMode: 'always',
              imageData: base64Encode(utf8.encode(image)),
            ),
        ],
      );
      expect(await collect(settings), ['additional:one', 'additional:two']);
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
    /// Everything the image service was sent, pictures left out.
    Future<String> promptFor(
      List<ImagePerson> people, {
      ImageGenApiType type = ImageGenApiType.openai,
      String model = 'gpt-image-1',
    }) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      late String prompt;
      server.listen((request) async {
        final body = await request.fold<List<int>>(
          [],
          (all, b) => all..addAll(b),
        );
        prompt = utf8.decode(body, allowMalformed: true);
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'images': ['iVBORw0KGgo='],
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
        settings: ImageGenSettings(
          enabled: true,
          apiType: type,
          customEndpoint: 'http://127.0.0.1:${server.port}',
          customApiKey: 'k',
          useSameEndpoint: false,
          customModel: model,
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

    test('tags go to models of tags, words to the rest', () async {
      final people = [
        _alice(mode: ImagePersonMode.text, tags: '1girl, ginger'),
      ];
      for (final (type, model) in [
        (ImageGenApiType.a1111, ''),
        (ImageGenApiType.openai, 'nai-diffusion-4-5-full'),
        (ImageGenApiType.openai, 'wai-nsfw-illustrious'),
      ]) {
        final sent = await promptFor(people, type: type, model: model);
        expect(sent, contains('1girl, ginger'), reason: model);
        expect(sent, isNot(contains('red hair')), reason: model);
        expect(sent, isNot(contains('Character descriptions')), reason: model);
      }
      for (final model in ['gpt-image-1', 'gemini-3-pro-image', 'flux-2-pro']) {
        final sent = await promptFor(people, model: model);
        expect(sent, contains('- Alice: red hair'), reason: model);
        expect(sent, isNot(contains('ginger')), reason: model);
      }
    });

    test('what was picked goes, whatever the model reads', () async {
      final alice = _alice(mode: ImagePersonMode.text, tags: '1girl, ginger');
      final tags = await promptFor([
        alice.copyWith(lookForWords: ImageLook.tags),
      ]);
      expect(tags, contains('- Alice: 1girl, ginger'));
      expect(tags, isNot(contains('red hair')));

      final words = await promptFor([
        alice.copyWith(lookForTags: ImageLook.words),
      ], type: ImageGenApiType.a1111);
      expect(words, contains('red hair'));
      expect(words, isNot(contains('ginger')));
      // The pick is for models of the other kind.
      expect(
        await promptFor([alice.copyWith(lookForTags: ImageLook.words)]),
        contains('- Alice: red hair'),
      );
    });

    test('one of the two stands in for the other', () async {
      expect(
        await promptFor([
          _alice(mode: ImagePersonMode.text),
        ], type: ImageGenApiType.a1111),
        contains('red hair'),
      );
      expect(
        await promptFor([
          _bob(ImagePersonMode.text).copyWith(tags: '1boy, scar'),
        ]),
        contains('- Bob: 1boy, scar'),
      );
    });

    test('a description can go next to the pictures', () async {
      final picture = File(
        '${Directory.systemTemp.createTempSync('people').path}/a.png',
      )..writeAsBytesSync([1, 2, 3]);
      Future<String> sent(ImagePersonMode mode) => promptFor([
        _alice(mode: mode, avatar: false, pictures: [picture.path]),
      ]);
      expect(await sent(ImagePersonMode.image), isNot(contains('red hair')));
      final both = await sent(ImagePersonMode.both);
      expect(both, contains('- Alice: red hair'));
      expect(both, contains('name="image'));
    });
  });
}
