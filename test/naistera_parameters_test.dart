import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/services/naistera_image_provider.dart';

// Apart from the widget tests: their binding answers every request with 400.
void main() {
  test('the catalog decides the ranges and survives a save', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bodies = <Map<String, dynamic>>[];
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      if (raw.isNotEmpty) bodies.add(jsonDecode(raw) as Map<String, dynamic>);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'data_url': 'data:image/png;base64,AQI=',
          'models': [
            {
              'id': 'novelai-v4.5',
              'negative_prompt': true,
              'parameters': {
                'steps': {'min': 1, 'max': 40, 'default': 30},
                'sampler': {
                  'choices': ['a', 'b'],
                  'default': 'b',
                },
                'scale': {'min': 0, 'max': 10, 'default': 7.0},
                'cfg_rescale': null,
              },
            },
          ],
        }),
      );
      await request.response.close();
    });
    final provider = NaisteraImageProvider(
      baseUrl: 'http://${server.address.host}:${server.port}',
    );

    final saved =
        const ImageGenSettings(
          apiType: ImageGenApiType.naistera,
          naisteraModel: 'novelai-v4.5',
        ).copyWith(
          naisteraModels: await provider.fetchModels(apiKey: 'k'),
          naisteraGeneration: const NaisteraGenerationSettings(
            steps: 35,
            sampler: 'a',
            scale: 5.5,
            ucPreset: 'heavy',
            qualityTags: true,
          ),
        );
    final loaded = ImageGenSettingsCodec.fromJson(
      jsonDecode(jsonEncode(ImageGenSettingsCodec.toJson(saved)))
          as Map<String, dynamic>,
    );
    expect(loaded.naisteraGeneration, saved.naisteraGeneration);
    final rules = loaded.naisteraGenerationRules!;
    expect((rules.steps!.max, rules.defaultSampler), (40, 'b'));
    expect(rules.cfgRescale, isNull);

    await provider.generate(
      apiKey: 'k',
      model: 'novelai-v4.5',
      prompt: 'a cat',
      aspectRatio: '1:1',
      parameters: rules.requestFields(steps: 35, sampler: 'a', scale: 5.5),
    );
    expect(bodies.single, {
      'prompt': 'a cat',
      'aspect_ratio': '1:1',
      'model': 'novelai-v4.5',
      'steps': 35,
      'sampler': 'a',
      'scale': 5.5,
    });
  });
}
