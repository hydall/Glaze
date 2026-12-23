import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/chat_repo.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/active_selection_provider.dart';
import 'package:glaze_flutter/core/state/shared_prefs_provider.dart';
import 'package:glaze_flutter/features/plugins/providers/plugin_library_provider.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_variable_store.dart';
import 'package:glaze_flutter/features/plugins/runtime/tavo_shared_variables.dart';

const _chat = PluginVariableStore.tavoChatScope;
const _global = PluginVariableStore.tavoGlobalScope;

void main() {
  late AppDatabase db;
  late ChatRepo repo;
  late Directory temp;
  late Map<String, String> globals;
  late PluginVariableStore store;

  File ownFile(String id) => File('${temp.path}/$id.json');

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ChatRepo(db);
    temp = await Directory.systemTemp.createTemp('tavo_vars');
    globals = {};
    store = PluginVariableStore(
      chatRepo: repo,
      globalFile: ownFile,
      sharedFile: File('${temp.path}/shared.json'),
      readAppGlobals: () => globals,
      writeAppGlobals: (vars) => globals = vars,
    );
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<void> putChat(Map<String, String> vars) => repo.put(
    ChatSession(
      id: 's1',
      characterId: 'char',
      sessionIndex: 0,
      sessionVars: vars,
    ),
  );

  test(
    'chat variables kept before sharing move once, losing to shared',
    () async {
      final key = PluginVariableStore.chatKeyFor('p');
      await putChat({
        'mood': 'calm',
        key: jsonEncode({'mood': 'old', 'hp': 10, '__x': 'app', 'gone': null}),
      });

      expect(await store.read('p', _chat, 's1'), {'mood': 'calm', 'hp': 10});
      final vars = (await repo.getById('s1'))!.sessionVars;
      expect(vars.containsKey(key), isFalse);
      expect(vars['hp'], '10');
      expect(vars.containsKey('__x'), isFalse);

      // A removed variable does not come back.
      await store.update('p', _chat, 's1', (root) => root.remove('hp'));
      expect(await store.read('p', _chat, 's1'), {'mood': 'calm'});
    },
  );

  test('a write moves them too', () async {
    await putChat({
      PluginVariableStore.chatKeyFor('p'): jsonEncode({'hp': 10}),
    });
    final root = await store.update('p', _chat, 's1', (r) => r['mp'] = 5);
    expect(root, {'hp': 10, 'mp': 5});
  });

  test('chat variables too big to share stay where they were', () async {
    final key = PluginVariableStore.chatKeyFor('p');
    final big = 'x' * (kPluginVariableMaxBytes - 100);
    await putChat({
      'mine': 'y' * 200,
      key: jsonEncode({'big': big}),
    });
    expect((await store.read('p', _chat, 's1')).keys, ['mine']);
    expect((await repo.getById('s1'))!.sessionVars[key], contains(big));
  });

  test('global variables kept in the plugin file move to the app', () async {
    globals = {'best': '1'};
    await ownFile('p').writeAsString(jsonEncode({'best': 9, 'theme': 'dark'}));

    expect(await store.read('p', _global, null), {
      'best': '1',
      'theme': 'dark',
    });
    expect(globals['theme'], 'dark');
    expect(await ownFile('p').exists(), isFalse);
  });

  group('global variables too big to share', () {
    final big = 'x' * (kPluginVariableMaxBytes + 10);
    Future<Map<String, dynamic>> inFile(String id) async =>
        jsonDecode(await ownFile(id).readAsString()) as Map<String, dynamic>;

    test('stay in the plugin file and are read from there', () async {
      await ownFile(
        'p',
      ).writeAsString(jsonEncode({'db': big, 'theme': 'dark'}));

      expect(await store.read('p', _global, null), {
        'db': big,
        'theme': 'dark',
      });
      expect(globals, {'theme': 'dark'});
      expect(await inFile('p'), {'db': big});
      expect(await store.read('other', _global, null), {'theme': 'dark'});
    });

    test('of two plugins are both kept', () async {
      final half = 'y' * (kPluginVariableMaxBytes * 2 ~/ 3);
      await ownFile('a').writeAsString(jsonEncode({'a_db': half}));
      await ownFile('b').writeAsString(jsonEncode({'b_db': half}));

      expect((await store.read('a', _global, null))['a_db'], half);
      expect((await store.read('b', _global, null))['b_db'], half);
      expect(globals.keys, ['a_db']);
    });

    test('can be written, changed and removed', () async {
      globals = {'best': '1'};
      await store.update('p', _global, null, (r) => r['db'] = big);
      expect(globals, {'best': '1'});

      // Another write leaves it alone.
      await store.update('p', _global, null, (r) => r['hp'] = 5);
      expect((await store.read('p', _global, null)), {
        'best': '1',
        'db': big,
        'hp': 5,
      });

      // Small enough now, so it is shared.
      await store.update('p', _global, null, (r) => r['db'] = 'small');
      expect(globals['db'], 'small');
      expect(await ownFile('p').exists(), isFalse);

      // And grown again.
      await store.update('p', _global, null, (r) => r['db'] = big);
      expect(globals.containsKey('db'), isFalse);
      await store.update('p', _global, null, (r) => r.remove('db'));
      expect((await store.read('p', _global, null)), {'best': '1', 'hp': 5});
      expect(await ownFile('p').exists(), isFalse);
    });

    test('are refused past the size of the plugin file', () async {
      globals = {'best': '1'};
      await expectLater(
        store.update(
          'p',
          _global,
          null,
          (r) => r
            ..['best'] = '2'
            ..['db'] = 'x' * (kPluginGlobalVariableMaxBytes + 1),
        ),
        throwsStateError,
      );
      expect(globals, {'best': '1'});
      expect(await ownFile('p').exists(), isFalse);
    });

    test('may not take the name of an app entry', () async {
      await expectLater(
        store.update('p', _global, null, (r) => r['__x'] = big),
        throwsArgumentError,
      );
    });
  });

  test('sameSharedVariables ignores the app entries only', () {
    const a = {'hp': '1', '__historyAnchor': 'x', 'sessionName': 'A'};
    expect(sameSharedVariables(a, const {'hp': '1'}), isTrue);
    expect(sameSharedVariables(a, const {'hp': '2'}), isFalse);
    expect(sameSharedVariables(a, const {}), isFalse);
    expect(sameSharedVariables(const {}, const {'hp': '1'}), isFalse);
    expect(
      sameSharedVariables(
        const {'hp': '1'},
        const {'hp': '1', kSharedVariableTypesKey: '["hp"]'},
      ),
      isFalse,
    );
  });

  test(
    'a prompt build does not undo global variables written during it',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final prefs = await c.read(sharedPreferencesProvider.future);
      final ref = c.read(pluginRefProvider);
      const before = {'turn': '1', 'old': 'x', 'best': '1'};
      // A plugin wrote `best` while the prompt was being built.
      c.read(globalVarsProvider.notifier).state = {...before, 'best': '9'};
      await applyGlobalVarChangesRef(
        ref,
        before: before,
        after: const {'turn': '2', 'best': '1'},
      );
      expect(c.read(globalVarsProvider), {'turn': '2', 'best': '9'});
      expect(jsonDecode(prefs.getString('globalVars')!), {
        'turn': '2',
        'best': '9',
      });
    },
  );
}
