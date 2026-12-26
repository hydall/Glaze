import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_presets.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_services.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';

ImageGenSettings _reload(ImageGenSettings s) => ImageGenSettingsCodec.fromJson(
  jsonDecode(jsonEncode(ImageGenSettingsCodec.toJson(s)))
      as Map<String, dynamic>,
);

const _base = ImageGenSettings(
  enabled: true,
  useSameEndpoint: false,
  customEndpoint: 'https://proxy.example/v1',
  customApiKey: 'proxy-key',
  customModel: 'proxy-model',
  openaiSize: '512x512',
  references: [ReferenceImage(name: 'Alice', imageData: 'PICTURE')],
  styles: [ImageStyle(id: 's', name: 'Ink')],
  activeStyleId: 's',
  comfyui: ComfyUiImageSettings(
    workflows: [ComfyUiWorkflow(id: 'w', name: 'W', json: '{}')],
    activeWorkflowId: 'w',
  ),
);

void main() {
  test('settings from before presets become the first one', () {
    final s = _reload(_base).withPresets;
    expect(s.presets, hasLength(1));
    expect(s.activePreset.name, isEmpty);
    expect(s.customApiKey, 'proxy-key');
  });

  test('a new preset is empty and leaves the old one intact', () {
    final second = _reload(_base.withNewPreset(id: '2', name: 'Second'));
    expect(second.provider, ImageGenProvider.chatGpt);
    expect(second.customApiKey, isEmpty);
    expect(second.activePreset.name, 'Second');

    final edited = second.copyWith(customApiKey: 'openai-key');
    final first = _reload(edited.withPreset(edited.presets.first.id));
    expect(first.customEndpoint, 'https://proxy.example/v1');
    expect(first.customApiKey, 'proxy-key');
    expect(first.customModel, 'proxy-model');
    expect(first.openaiSize, '512x512');
    expect(first.comfyui.activeWorkflowId, 'w');
    expect(first.withPreset('2').customApiKey, 'openai-key');
  });

  test('keys of other providers stay in their preset', () {
    final s = _base.withProvider(ImageGenProvider.naistera).copyWith(
      naisteraApiKey: 'nai-key',
    );
    final second = s.withNewPreset(id: '2', name: 'Second');
    expect(second.naisteraApiKey, isEmpty);
    expect(
      second.withProvider(ImageGenProvider.custom).customApiKey,
      isEmpty,
    );
    final back = second.withPreset(s.withPresets.activePresetId);
    expect(back.naisteraApiKey, 'nai-key');
    expect(back.withProvider(ImageGenProvider.custom).customApiKey, 'proxy-key');
  });

  test('libraries and switches are shared, and not copied into presets', () {
    var s = _base.withNewPreset(id: '2', name: 'Second');
    expect(s.enabled, isTrue);
    expect(s.references, _base.references);
    expect(s.activeStyleId, 's');
    expect(s.comfyui.workflows, _base.comfyui.workflows);
    s = s.copyWith(styles: const [], activeStyleId: '');
    s = s.withPreset(s.presets.first.id);
    expect(s.styles, isEmpty);
    expect(jsonEncode(s.presets.last.settings), isNot(contains('PICTURE')));
    for (final preset in s.presets) {
      expect(preset.settings.containsKey('presets'), isFalse);
    }
  });

  test('deleting', () {
    final s = _base.withNewPreset(id: '2', name: 'Second');
    final firstId = s.presets.first.id;
    final other = s.withoutPresets({firstId});
    expect(other.activePresetId, '2');
    expect(other.presets, hasLength(1));

    final active = s.withoutPresets({'2'});
    expect(active.activePresetId, firstId);
    expect(active.customApiKey, 'proxy-key');

    final none = s.withoutPresets({firstId, '2'});
    expect(none.presets, hasLength(1));
    expect(none.customApiKey, isEmpty);
    expect(none.references, _base.references);
  });
}
