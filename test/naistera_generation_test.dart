import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_prompt_builder.dart';
import 'package:glaze_flutter/features/image_gen/widgets/naistera_generation_fields.dart';

void main() {
  const v45 = ImageGenSettings(
    apiType: ImageGenApiType.naistera,
    naisteraModel: 'novelai-v4.5',
  );

  group('request fields', () {
    test('nothing is sent until the user sets something', () {
      expect(v45.naisteraGenerationRules!.requestFields(), isEmpty);
    });

    test('values are brought into the range of the model', () {
      Map<String, Object> fields(String model) => v45
          .copyWith(naisteraModel: model)
          .naisteraGenerationRules!
          .requestFields(
            steps: 28,
            sampler: 'k_euler',
            scale: 12,
            cfgRescale: 0.4,
          );
      expect(fields('novelai-v4.5'), {
        'steps': 28,
        'sampler': 'k_euler',
        'scale': 10.0,
        'cfg_rescale': 0.4,
      });
      expect(fields('novelai-v5')['steps'], 23);
      // Medium has one step count, one sampler and no CFG rescale.
      expect(fields('novelai-v5-medium'), {'scale': 10.0});
    });

    test('a sampler the model does not know is left out', () {
      expect(
        v45.naisteraGenerationRules!.requestFields(sampler: 'ddim'),
        isEmpty,
      );
    });

    test('models without parameters have no rules', () {
      expect(
        v45.copyWith(naisteraModel: 'nano-banana-2').naisteraGenerationRules,
        isNull,
      );
    });
  });

  group('quality tags', () {
    String tagged(String prompt) =>
        NaisteraConstants.withQualityTags(prompt, 'novelai-v5');

    test('close the scene', () {
      expect(tagged('a cat, '), 'a cat, very aesthetic, masterpiece, no text');
    });

    test('stay ahead of the character lines', () {
      expect(
        tagged('a park\n\n\\| tall\n\\| red hair'),
        'a park, very aesthetic, masterpiece, no text\n\\| tall\n\\| red hair',
      );
    });

    test('are not drawn with a spoken line', () {
      expect(
        tagged('a park\nText: "Hi"'),
        'a park, very aesthetic, masterpiece\nText: "Hi"',
      );
    });
  });

  group('negative prompt', () {
    test('is only the user\'s own text by default', () {
      expect(naisteraNegativePrompt(v45), '');
      expect(
        naisteraNegativePrompt(v45.copyWith(naisteraNegativePrompt: 'hat')),
        'hat',
      );
    });

    test('a preset goes in front of it', () {
      final negative = naisteraNegativePrompt(
        v45.copyWith(
          naisteraNegativePrompt: 'hat',
          naisteraGeneration: const NaisteraGenerationSettings(
            ucPreset: 'heavy',
          ),
        ),
      );
      expect(negative, contains('worst quality'));
      expect(negative, endsWith(', hat'));
    });

    test('is empty for a model that takes none', () {
      expect(
        naisteraNegativePrompt(
          v45.copyWith(
            naisteraModel: 'nano-banana-2',
            naisteraNegativePrompt: 'hat',
          ),
        ),
        '',
      );
    });
  });

  group('settings rows', () {
    late ImageGenSettings current;

    Future<void> pump(WidgetTester tester, String model) async {
      current = v45.copyWith(naisteraModel: model);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                children: buildNaisteraGenerationFields(
                  current,
                  onUpdate: (next) => setState(() => current = next),
                  showOptions:
                      <T>({
                        required title,
                        required items,
                        required labelBuilder,
                        required isSelected,
                        required onSelected,
                      }) {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('a number is kept in range and can be cleared', (tester) async {
      await pump(tester, 'novelai-v5');
      final steps = find.byType(EditableText).first;
      await tester.enterText(steps, '50');
      expect(current.naisteraGeneration.steps, 23);
      await tester.enterText(steps, '');
      expect(current.naisteraGeneration.steps, isNull);
    });

    testWidgets('only what the model takes is shown', (tester) async {
      await pump(tester, 'novelai-v5');
      expect(find.byType(EditableText), findsNWidgets(3));
      expect(find.text('Sampler'), findsOneWidget);

      await pump(tester, 'nano-banana-2');
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Add quality tags'), findsNothing);
    });

    testWidgets('Medium leaves only guidance and quality tags', (tester) async {
      await pump(tester, 'novelai-v5-medium');
      expect(find.byType(EditableText), findsOneWidget);
      expect(find.text('Sampler'), findsNothing);
      expect(find.text('Add quality tags'), findsOneWidget);
    });
  });
}
