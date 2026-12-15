import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/import/silly_tavern_preset_parser.dart';
import 'package:glaze_flutter/core/models/preset.dart';
import 'package:glaze_flutter/features/presets/preset_export.dart';

/// "Send empty blocks" is a preset-wide switch. It used to sit on each block,
/// so older presets and exports carry it there instead.
void main() {
  Map<String, dynamic> block(String id, {bool? sendEmpty}) => {
    'id': id,
    'name': id,
    'role': 'system',
    'content': '',
    'sendEmptyBlock': ?sendEmpty,
  };

  group('stored preset', () {
    test('defaults to off', () {
      final preset = Preset.fromJson({
        'id': 'p',
        'name': 'P',
        'blocks': [block('a')],
      });
      expect(preset.sendEmptyBlocks, isFalse);
    });

    test('turns on when any old block had it on', () {
      final preset = Preset.fromJson({
        'id': 'p',
        'name': 'P',
        'blocks': [block('a'), block('b', sendEmpty: true)],
      });
      expect(preset.sendEmptyBlocks, isTrue);
    });

    test('the preset key wins over leftover block keys', () {
      final preset = Preset.fromJson({
        'id': 'p',
        'name': 'P',
        'sendEmptyBlocks': false,
        'blocks': [block('a', sendEmpty: true)],
      });
      expect(preset.sendEmptyBlocks, isFalse);
    });

    test('survives a JSON round trip', () {
      const preset = Preset(id: 'p', name: 'P', sendEmptyBlocks: true);
      expect(Preset.fromJson(preset.toJson()).sendEmptyBlocks, isTrue);
    });
  });

  group('export and import', () {
    test('round-trips through the SillyTavern export', () {
      const preset = Preset(
        id: 'p',
        name: 'P',
        sendEmptyBlocks: true,
        blocks: [
          PresetBlock(id: 'main', name: 'Main', role: 'system', content: ''),
        ],
      );
      final json = presetExportJson(preset);
      expect(json['sendEmptyBlocks'], isTrue);
      expect(parseSillyTavernPreset(json, 'p.json').sendEmptyBlocks, isTrue);
    });

    test('an old export with the flag on a prompt turns it on', () {
      final json = {
        'name': 'Old',
        'prompts': [
          {
            'identifier': 'main',
            'name': 'Main',
            'role': 'system',
            'content': '',
            'sendEmptyBlock': true,
          },
        ],
      };
      expect(parseSillyTavernPreset(json, 'old.json').sendEmptyBlocks, isTrue);
    });
  });
}
