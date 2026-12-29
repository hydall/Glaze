import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_prompt_builder.dart';
import 'package:glaze_flutter/features/image_gen/widgets/reference_library_section.dart';
import 'package:glaze_flutter/features/image_gen/widgets/rows.dart';

/// NovelAI reads the prompt as tags and takes its references natively, so the
/// prose Glaze writes about references for chat-style image models must not
/// reach it: it drew "Character reference descriptions: …" into a corner of
/// the image.
const _refs = [
  {'source': 'char', 'name': 'Hope', 'description': 'Hope'},
  {'source': 'additional', 'name': 'Zoe', 'description': 'red-haired\nmage'},
  {'source': 'context', 'name': 'context', 'description': ''},
];

void main() {
  group('reference text in the prompt', () {
    test('a service with bare pictures is told who is on which', () {
      for (final settings in const [
        ImageGenSettings(
          apiType: ImageGenApiType.openai,
          customModel: 'gpt-image-2',
        ),
        ImageGenSettings(
          apiType: ImageGenApiType.routmy,
          routmyModel: 'openai/gpt-image-2',
        ),
        ImageGenSettings(apiType: ImageGenApiType.xai),
      ]) {
        expect(
          withReferenceWords('two people talk', settings, _refs),
          'Reference image 1 shows "Hope". '
          'Reference image 2 shows "Zoe": red-haired mage.\n\n'
          '$referenceInstruction\n\ntwo people talk',
        );
      }
    });

    test('Electron Hub is told only about the picture it gets', () {
      final prompt = withReferenceWords(
        'two people talk',
        const ImageGenSettings(apiType: ImageGenApiType.electronhub),
        _refs,
      );

      expect(prompt, contains('"Hope"'));
      expect(prompt, isNot(contains('Zoe')));
    });

    test('a service that captions its pictures is not told twice', () {
      for (final settings in const [
        ImageGenSettings(apiType: ImageGenApiType.gemini),
        ImageGenSettings(apiType: ImageGenApiType.openrouter),
        ImageGenSettings(apiType: ImageGenApiType.naistera),
        ImageGenSettings(
          apiType: ImageGenApiType.routmy,
          routmyModel: 'google/gemini-3.1-flash-image-preview',
        ),
      ]) {
        expect(
          withReferenceWords('two people talk', settings, _refs),
          '$referenceInstruction\n\ntwo people talk',
        );
      }
    });

    test('a caption carries the name and what is known about it', () {
      expect(referenceCaption(_refs[0]), 'Hope');
      expect(referenceCaption(_refs[1]), 'Zoe: red-haired mage');
      expect(referenceCaption(const {'description': 'a hat'}), 'a hat');
    });

    test('clothing is left to the scene', () {
      expect(referenceInstruction, contains('Clothing, pose and expression'));
    });

    test('nothing is added without pictures', () {
      const settings = ImageGenSettings(apiType: ImageGenApiType.gemini);
      expect(withReferenceWords('a cat', settings, const []), 'a cat');
    });

    test('NovelAI gets the prompt alone', () {
      const settings = ImageGenSettings(apiType: ImageGenApiType.novelai);
      expect(
        withReferenceWords('two people talk', settings, _refs),
        'two people talk',
      );
    });

    test('appearance text goes as bare lines when asked', () {
      final block = buildCharacterDescriptionPromptBlock(
        references: const [],
        charDescription: 'red hair, green eyes',
        userDescription: 'tall, glasses',
        plain: true,
      );
      expect(block, 'red hair, green eyes\ntall, glasses');

      final labelled = buildCharacterDescriptionPromptBlock(
        references: const [],
        charDescription: 'red hair, green eyes',
      );
      expect(labelled, startsWith('Character descriptions:'));
    });
  });

  group('References group', () {
    Future<void> pump(
      WidgetTester tester,
      ImageGenSettings settings, {
      int maxReferences = 4,
      ValueChanged<ImageGenSettings>? onUpdate,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => SingleChildScrollView(
                  child: Column(
                    children: buildReferencesGroup(
                      context: context,
                      settings: settings,
                      maxReferences: maxReferences,
                      onUpdate: onUpdate ?? (_) {},
                      pickImage: () async => null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('asks nothing about the words in the prompt', (tester) async {
      for (final type in [ImageGenApiType.gemini, ImageGenApiType.novelai]) {
        await pump(tester, ImageGenSettings(apiType: type));

        expect(find.text('imggen_send_user_avatar'), findsOneWidget);
        expect(find.text('imggen_image_context_enabled'), findsOneWidget);
        expect(find.byType(ImageGenTextFieldItem), findsNothing);
      }
    });

    testWidgets('a model without pictures offers the character as text only', (
      tester,
    ) async {
      await pump(
        tester,
        const ImageGenSettings(apiType: ImageGenApiType.a1111),
        maxReferences: 0,
      );

      expect(find.text('imggen_person_no_pictures'), findsOneWidget);
      expect(find.text('imggen_send_user_avatar'), findsNothing);
      await tester.tap(find.text('imggen_char_mode'));
      await tester.pumpAndSettle();
      expect(find.text('imggen_char_mode_text'), findsOneWidget);
      expect(find.text('imggen_char_mode_image'), findsNothing);
    });

    testWidgets('the character picker turns the avatar off', (tester) async {
      ImageGenSettings? updated;
      await pump(
        tester,
        const ImageGenSettings(
          apiType: ImageGenApiType.gemini,
          sendCharAvatar: true,
        ),
        onUpdate: (s) => updated = s,
      );

      expect(find.text('imggen_char_mode_image'), findsOneWidget);
      await tester.tap(find.text('imggen_char_mode'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('imggen_char_mode_off').last);
      await tester.pumpAndSettle();

      expect(updated?.sendCharAvatar, isFalse);
    });
  });
}
