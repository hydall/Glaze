import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/widgets/model_fields.dart';

void main() {
  const aniworld = 'https://novelai.api.aniworldai.org/v1';

  test('the settings survive saving', () {
    const saved = ImageGenSettings(
      resoldNovelAI: NaisteraGenerationSettings(
        steps: 20,
        sampler: 'k_euler',
        ucPreset: 'heavy',
        seed: 42,
        noiseSchedule: 'exponential',
        varietyBoost: true,
      ),
      resoldNovelAINegative: 'hat',
    );
    final loaded = ImageGenSettingsCodec.fromJson(
      jsonDecode(jsonEncode(ImageGenSettingsCodec.toJson(saved)))
          as Map<String, dynamic>,
    );
    expect(loaded.resoldNovelAI, saved.resoldNovelAI);
    expect(loaded.resoldNovelAINegative, 'hat');
  });

  testWidgets('shows the rows of the model', (tester) async {
    Future<void> show(String url, String model) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: buildOpenaiModelFields(
                ImageGenSettings(
                  useSameEndpoint: false,
                  customEndpoint: url,
                  customModel: model,
                ),
                isFetching: false,
                onFetchModels: () {},
                onUpdate: (_) {},
                showOptions: _noOptions,
              ),
            ),
          ),
        ),
      ),
    );
    Matcher rows(bool shown) => shown ? findsOneWidget : findsNothing;
    Future<void> check(
      String url,
      String model, {
      required bool nai,
      required bool scale,
      required bool sampler,
      bool seed = false,
    }) async {
      await show(url, model);
      expect(find.text('Undesired content'), rows(nai));
      expect(find.text('Quality'), rows(!nai));
      expect(find.textContaining('Prompt guidance'), rows(scale));
      expect(find.text('Sampler'), rows(sampler));
      expect(find.text('Seed'), rows(seed));
      // V5 is refused with either of these.
      expect(find.text('Noise schedule'), rows(seed && sampler));
      expect(find.text('Variety boost'), rows(seed && sampler));
    }

    const ddt = 'https://api-eo.ddtnew.com/v1';
    await check(ddt, 'gpt-image-1', nai: false, scale: false, sampler: false);
    await check(
      ddt,
      'nai-diffusion-5-full',
      nai: true,
      scale: false,
      sampler: false,
    );
    await check(
      aniworld,
      'nai-v5-medium-image',
      nai: true,
      scale: true,
      sampler: false,
      seed: true,
    );
    await check(
      aniworld,
      'nai-v4.5-full-image',
      nai: true,
      scale: true,
      sampler: true,
      seed: true,
    );
  });
}

void _noOptions<T>({
  required String title,
  required List<T> items,
  required String Function(T) labelBuilder,
  required bool Function(T) isSelected,
  required void Function(T) onSelected,
}) {}
