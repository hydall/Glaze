import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_characters.dart';

void main() {
  ({String scene, List<String> characters}) split(String p, {int max = 6}) =>
      splitNovelAICharacters(p, max: max);

  group('splitting', () {
    test('the scene comes first, each | starts a character', () {
      final it = split('2girls, park | red hair, \\| blue hair\n|');
      expect(it.scene, '2girls, park');
      expect(it.characters, ['red hair', 'blue hair']);
    });

    test('emoticon tags and the randomizer are left alone', () {
      for (final prompt in ['1girl, :|, park', 'a |_| b', '||red|blue|| hat']) {
        final it = split(prompt);
        expect(it.scene, prompt);
        expect(it.characters, isEmpty);
      }
    });

    test('characters past the limit stay in the scene', () {
      final it = split('park | a | b | c', max: 2);
      expect(it.scene, 'park, c');
      expect(it.characters, ['a', 'b']);
    });
  });

  group('people', () {
    const ann = (name: 'Ann Lee', appearance: 'red hair,\ngreen eyes');
    const max = (name: 'Max', appearance: 'tall');

    test('each gets a part of their own', () {
      expect(
        addNovelAIPeople('1girl, 1boy, park', [ann, max]),
        '1girl, 1boy, park\n| red hair, green eyes\n| tall',
      );
      expect(
        addNovelAIPeople('a walk in the rain', [ann, max]),
        'a walk in the rain\n| red hair, green eyes\n| tall',
      );
    });

    test('nobody is added to a scene that counts fewer people', () {
      expect(
        addNovelAIPeople('1girl, solo, park', [ann, max]),
        '1girl, solo, park, red hair, green eyes, tall',
      );
      expect(addNovelAIPeople('no humans, sea', [max]), 'no humans, sea, tall');
      expect(addNovelAIPeople('solo, park', [max]), 'solo, park\n| tall');
    });

    test('a part that names the person takes the appearance', () {
      expect(
        addNovelAIPeople('park | boy, Max, coat | girl, ann, smile', [
          ann,
          max,
        ]),
        'park\n| boy, Max, coat, tall\n| girl, ann, smile, red hair, green eyes',
      );
    });

    test('an unknown person does not become one more character', () {
      expect(
        addNovelAIPeople('park | girl | Maxine', [max]),
        'park, tall\n| girl\n| Maxine',
      );
    });

    test('a spoken line stays last', () {
      expect(
        addNovelAIPeople('solo, park\nText: "Hi"', [ann, max]),
        'solo, park, red hair, green eyes, tall\nText: "Hi"',
      );
      expect(
        addNovelAIPeople('park | Max, Text: "Hi"', [max]),
        'park\n| Max, tall\nText: "Hi"',
      );
    });

    test('an empty description changes nothing', () {
      expect(
        addNovelAIPeople('park', [(name: 'Max', appearance: ' ')]),
        'park',
      );
    });
  });
}
