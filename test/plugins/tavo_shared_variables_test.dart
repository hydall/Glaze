import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/plugins/runtime/tavo_shared_variables.dart';

void main() {
  test('app entries are not variables', () {
    for (final name in [
      '__historyAnchor',
      '__plugin_variables:x',
      'sessionName',
      'branchedAt',
      'glaze_beauty_state',
    ]) {
      expect(isAppVariableEntry(name), isTrue, reason: name);
    }
    expect(isAppVariableEntry('mood'), isFalse);
  });

  test('values round-trip through the stored strings', () {
    final stored = <String, String>{'sessionName': 'Mine'};
    writeSharedVariables(stored, {
      'mood': 'calm',
      'hp': 10,
      'room': {'name': 'Kitchen'},
      'flag': true,
    });
    expect(stored['mood'], 'calm');
    expect(stored['hp'], '10');
    expect(stored['room'], '{"name":"Kitchen"}');
    expect(stored['sessionName'], 'Mine');
    expect(stored[kSharedVariableTypesKey], '["flag","hp","room"]');
    expect(readSharedVariables(stored), {
      'mood': 'calm',
      'hp': 10,
      'room': {'name': 'Kitchen'},
      'flag': true,
    });
  });

  test('a string that looks like JSON stays a string', () {
    final stored = <String, String>{};
    writeSharedVariables(stored, {'n': '10'});
    expect(readSharedVariables(stored), {'n': '10'});
    expect(stored.containsKey(kSharedVariableTypesKey), isFalse);
  });

  test('removed names are dropped with their type', () {
    final stored = <String, String>{};
    writeSharedVariables(stored, {'hp': 10, 'mood': 'calm'});
    writeSharedVariables(stored, {'mood': 'calm'});
    expect(stored, {'mood': 'calm'});
  });

  test('reserved names cannot be written', () {
    expect(
      () => writeSharedVariables({}, {'sessionName': 'x'}),
      throwsArgumentError,
    );
    expect(() => writeSharedVariables({}, {'__x': 'x'}), throwsArgumentError);
  });

  test('only Tavo plugins use the shared scopes', () {
    expect(pluginVariableScope('tavo', 'chat'), 'tavoChat');
    expect(pluginVariableScope('tavo', 'global'), 'tavoGlobal');
    expect(pluginVariableScope('tavo', 'shared'), 'shared');
    expect(pluginVariableScope(null, 'chat'), 'chat');
  });
}
