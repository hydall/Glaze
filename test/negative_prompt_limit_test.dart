import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/services/negative_prompt_limit.dart';

void main() {
  test('leaves a prompt that fits exactly as it was written', () {
    const text = 'lowres,lowres ,  bad_hands,\nbad hands';
    expect(fitNegativePrompt(text, text.length), text);
  });

  test('drops repeats first and keeps every distinct tag', () {
    expect(
      fitNegativePrompt('lowres, bad_hands, Lowres, bad hands, text', 25),
      'lowres, bad_hands, text',
    );
  });

  test('then drops whole tags from the end', () {
    expect(
      fitNegativePrompt('lowres, blurry, bad anatomy', 20),
      'lowres, blurry',
    );
  });

  test('a weighted tag is not a repeat of the plain one', () {
    expect(fitNegativePrompt('3d, 1.3::3d::, 3d, 3d, 3d', 16), '3d, 1.3::3d::');
  });

  test('never cuts inside a weight or bracket group', () {
    expect(
      fitNegativePrompt('lowres, 1.5::blurry, text::, logo', 20),
      'lowres',
    );
    expect(fitNegativePrompt('lowres, {{blurry, text}}, logo', 20), 'lowres');
    expect(
      fitNegativePrompt('1.5::a, b::, 1.5::a, b::, toon (style)', 25),
      '1.5::a, b::, toon (style)',
    );
  });

  test('a mark that is never closed groups nothing', () {
    expect(fitNegativePrompt('>:(, lowres, blurry', 12), '>:(, lowres');
    expect(fitNegativePrompt('1.5::a, b, lowres', 10), '1.5::a, b');
  });

  test('cuts a single piece longer than the limit', () {
    expect(fitNegativePrompt('a' * 30, 10), 'a' * 10);
  });

  test('never cuts inside a group that alone exceeds the limit', () {
    final weight = '1.5::${'a, ' * 30}::';
    final braces = '{{${'a, ' * 30}}}';
    expect(fitNegativePrompt(weight, 10), isEmpty);
    expect(fitNegativePrompt(braces, 10), isEmpty);
    expect(fitNegativePrompt('keep $weight', 10), 'keep');
    // The tags after it still fit.
    expect(fitNegativePrompt('$braces, lowres', 10), 'lowres');
  });

  group('what the prompt asks for is not banned', () {
    const page = '1boy, comic, main frame';
    const banned = 'lowres, text, multiple views, blank page';

    test('a comic page keeps its frames, and its line when it has one', () {
      expect(negativeFor(page, banned), 'lowres, text');
      expect(negativeFor('$page | boy, Text: Hello', banned), 'lowres');
      expect(negativeFor('$page, «Hello»', banned), 'lowres');
      expect(negativeFor('1girl, Text: Hello', 'text, collage'), 'collage');
    });

    test('any other picture is sent the negative as it was written', () {
      const own = 'lowres,text ,  blank page';
      expect(negativeFor('1girl, solo, park', own), own);
      expect(negativeFor('1girl, comic book shop, 1.2::text::', own), own);
      expect(negativeFor(page, 'lowres,bad  hands'), 'lowres,bad  hands');
    });

    test('the page is recognised however the tag is written', () {
      for (final tag in ['1.2::comic::', '{comic}', '4koma', '2 panels']) {
        expect(negativeFor('1boy, $tag', banned), 'lowres, text');
      }
    });

    test('groups lose only the tag, and are gone when nothing is left', () {
      expect(
        negativeFor(page, '1.5::blurry, multiple_views::, {{blank page}}, 3d'),
        '1.5::blurry::, 3d',
      );
      expect(negativeFor(page, '(Multiple views:1.3), 3d'), '3d');
    });
  });
}
