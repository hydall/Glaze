import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/chat_repo.dart';
import 'package:glaze_flutter/core/db/repositories/llm_request_capture_repo.dart';
import 'package:glaze_flutter/core/db/repositories/lorebook_repo.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';
import 'package:glaze_flutter/core/llm/transport/llm_call_event.dart';
import 'package:glaze_flutter/core/llm/transport/llm_request_capture.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/global_regex_provider.dart';
import 'package:glaze_flutter/core/state/lorebook_provider.dart';
import 'package:glaze_flutter/features/chat/composer_text_bridge.dart';
import 'package:glaze_flutter/features/chat/services/prompt_capture_view_service.dart';
import 'package:glaze_flutter/features/plugins/models/installed_plugin.dart';
import 'package:glaze_flutter/features/plugins/models/plugin_manifest.dart';
import 'package:glaze_flutter/features/plugins/models/plugin_settings_schema.dart';
import 'package:glaze_flutter/features/plugins/providers/plugin_library_provider.dart';
import 'package:glaze_flutter/features/plugins/runtime/api/chats_api.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_api.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_bridge_service.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_file_store.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_network.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_request_capture.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_package_server.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_message_diff.dart';
import 'package:glaze_flutter/features/plugins/runtime/plugin_variable_store.dart';
import 'package:glaze_flutter/features/plugins/runtime/tavo_shared_variables.dart';
import 'package:glaze_flutter/features/plugins/services/plugin_manifest_parser.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

class _FakeUi implements PluginUi {
  final toasts = <String>[];
  final consents = <String>[];
  PluginConsentAnswer? answer = PluginConsentAnswer.deny;

  @override
  void toast(String pluginName, String text) => toasts.add(text);
  @override
  Future<void> openUrl(String url) async {}
  @override
  Future<String?> select(
    String pluginName,
    List<PluginOption> options, {
    String? title,
    String? defaultValue,
  }) async => options.first.value;
  @override
  Future<Map<String, Object?>> ask({
    required String pluginName,
    required String question,
    required List<PluginOption> options,
    required bool allowOther,
    String? placeholder,
    String? defaultValue,
  }) async => {'status': 'cancelled'};
  @override
  Future<PluginConsentAnswer?> consent({
    required String pluginName,
    required String permission,
    required String summary,
  }) async {
    consents.add('$pluginName:$permission:$summary');
    return answer;
  }

  @override
  Future<void> previewImage(Uint8List bytes) async {}
  @override
  Future<void> share(Uint8List bytes, String filename) async {}
  @override
  Future<List<PickedPluginFile>> pickFiles({
    required bool multiple,
    List<String>? extensions,
  }) async => const [];
  @override
  Future<void> openChat(String characterId, int sessionIndex) async {}
}

class _FakeHost implements PluginApiHost {
  _FakeHost(this.ref, this.variables, this.dataRoot);

  @override
  final Ref ref;
  @override
  final PluginVariableStore variables;
  final String dataRoot;
  @override
  final _FakeUi ui = _FakeUi();
  String composerText = '';
  final varPushes = <String>[];

  @override
  String get charId => 'char';
  @override
  String? get sessionId => 's1';
  @override
  ComposerTextAccess? composer() => ComposerTextAccess(
    read: () => composerText,
    write: (t) => composerText = t,
    send: () async => true,
  );
  @override
  PluginFileStore files(String pluginId) =>
      PluginFileStore(dataDir: '$dataRoot/$pluginId');
  @override
  void variablesChanged(
    String pluginId,
    String scope,
    Map<String, dynamic> root,
  ) => varPushes.add('$pluginId/$scope:${jsonEncode(root)}');
  @override
  void sharedVariablesChanged(String scope, Map<String, dynamic> root) =>
      varPushes.add('*/$scope:${jsonEncode(root)}');
  final network = <String>[];
  @override
  void networkUsed(String pluginId, String host, {required bool blocked}) =>
      network.add('$host:${blocked ? 'blocked' : 'ok'}');
  final grants = <String>[];
  @override
  void allowed(String pluginId, String actionKey, String permission) =>
      grants.add(actionKey);
  final denials = <String>[];
  @override
  void denied(
    String pluginId,
    String pluginName,
    String actionKey, {
    required String permission,
    bool shown = true,
  }) => denials.add('$actionKey${shown ? '' : ':silent'}');
}

class _FailingLorebookRepo extends LorebookRepo {
  _FailingLorebookRepo(super.db);

  @override
  Future<List<Lorebook>> getAll() async =>
      throw StateError('lorebooks unreadable');
}

class _RecordingLorebookRepo extends LorebookRepo {
  _RecordingLorebookRepo(super.db, this.onWrite);

  final void Function() onWrite;

  @override
  Future<void> setActivationTargets(
    Map<String, ({String scope, String? targetId})> targets,
  ) async {
    onWrite();
    await super.setActivationTargets(targets);
  }
}

InstalledPlugin _plugin(
  List<String> permissions, {
  Set<String> grants = const {},
  Set<String> revoked = const {},
  Set<String>? networkHosts,
  Set<String> blockedHosts = const {},
  List<String> hosts = const [],
  bool localNetwork = false,
  List<Map<String, Object?>> settings = const [],
  Map<String, Object?> config = const {},
  String id = 'test.plugin',
  String? compat,
}) => InstalledPlugin(
  manifest: parsePluginManifest({
    'format': 1,
    'id': id,
    'compat': ?compat,
    'name': 'Test',
    'version': '1.0.0',
    'permissions': permissions,
    'hosts': hosts,
    if (settings.isNotEmpty) 'contributes': {'settings': settings},
  }),
  config: config,
  directory: '/nowhere',
  enabled: true,
  installedAt: 0,
  grants: grants,
  revoked: revoked,
  networkHosts: networkHosts,
  blockedHosts: blockedHosts,
  localNetwork: localNetwork,
);

void main() {
  late AppDatabase db;
  late Directory temp;
  late ProviderContainer container;
  late _FakeHost host;
  late List<String> alwaysAllowed;

  const session = ChatSession(
    id: 's1',
    characterId: 'char',
    sessionIndex: 0,
    messages: [
      ChatMessage(id: 'm1', role: 'assistant', content: 'Hi'),
      ChatMessage(id: 'm2', role: 'user', content: 'Hello', isHidden: true),
      ChatMessage(id: 'm3', role: 'assistant', content: 'How are you?'),
    ],
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('plugin_bridge_test');
    container = ProviderContainer(
      overrides: [appDbProvider.overrideWithValue(db)],
    );
    final chatRepo = ChatRepo(db);
    await chatRepo.put(session);
    host = _FakeHost(
      container.read(pluginRefProvider),
      PluginVariableStore(
        chatRepo: chatRepo,
        globalFile: (id) => File('${temp.path}/$id/variables.json'),
        sharedFile: File('${temp.path}/shared.json'),
      ),
      temp.path,
    );
    alwaysAllowed = [];
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    await temp.delete(recursive: true);
  });

  PluginBridgeService service(
    List<String> permissions, {
    Set<String> grants = const {},
    Set<String> revoked = const {},
    bool localNetwork = false,
    List<Map<String, Object?>> settings = const [],
    Map<String, Object?> config = const {},
  }) {
    var plugin = _plugin(
      permissions,
      grants: grants,
      revoked: revoked,
      localNetwork: localNetwork,
      settings: settings,
      config: config,
    );
    return PluginBridgeService(
      host: host,
      pluginById: (id) => id == plugin.id ? plugin : null,
      pluginName: (p) => 'Test',
      text: (key) => key,
      onAlwaysAllow: (id, permission) async {
        alwaysAllowed.add('$id:$permission');
        plugin = plugin.copyWith(grants: {...plugin.grants, permission});
      },
      onDeny: (id, permission) async =>
          plugin = plugin.copyWith(revoked: {...plugin.revoked, permission}),
    );
  }

  _FakeHost hostFor(ProviderContainer c) => _FakeHost(
    c.read(pluginRefProvider),
    PluginVariableStore(
      chatRepo: ChatRepo(db),
      globalFile: (id) => File('${temp.path}/$id/variables.json'),
      sharedFile: File('${temp.path}/shared.json'),
    ),
    temp.path,
  );

  PluginBridgeService serviceFor(PluginApiHost customHost) {
    final plugin = _plugin(const ['messages']);
    return PluginBridgeService(
      host: customHost,
      pluginById: (id) => id == plugin.id ? plugin : null,
      pluginName: (p) => 'Test',
      text: (key) => key,
      onAlwaysAllow: (id, permission) async {},
      onDeny: (id, permission) async {},
    );
  }

  Future<Map<String, dynamic>> call(
    PluginBridgeService s,
    String method, [
    Object? params,
    String pluginId = 'test.plugin',
  ]) => s.dispatch({'pluginId': pluginId, 'method': method, 'params': params});

  /// Stores captured requests in the test database, as the app does, and
  /// returns what the Prompt Inspector reads for the chat once every one
  /// has its outcome.
  Future<List<PromptCaptureView>> Function() captureRequests() {
    final repo = LlmRequestCaptureRepo(db);
    LlmRequestCapture.sink = repo;
    LlmCallEventCapture.sink = repo;
    addTearDown(() {
      LlmRequestCapture.sink = null;
      LlmCallEventCapture.sink = null;
    });
    return () async {
      var views = <PromptCaptureView>[];
      for (var i = 0; i < 100; i++) {
        views = await PromptCaptureViewService(repo).load('s1');
        if (views.isNotEmpty &&
            views.every((v) => v.transportOutcome != null)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return views;
    };
  }

  test(
    'denies methods the manifest does not grant, and unknown plugins',
    () async {
      final s = service(const []);
      final denied = await call(s, 'variables.get', ['x']);
      expect(denied['ok'], false);
      expect((denied['error'] as Map)['code'], 'permission_denied');
      final unknown = await call(s, 'ui.toast', ['hi'], 'other.plugin');
      expect((unknown['error'] as Map)['code'], 'permission_denied');
      final ok = await call(s, 'ui.toast', ['hi']);
      expect(ok['ok'], true);
      expect(host.ui.toasts, ['hi']);
      expect(
        pluginMethodsFor(_plugin(const [])),
        isNot(contains('composer.get')),
      );
      expect(
        pluginMethodsFor(_plugin(const ['composer'])),
        contains('composer.get'),
      );
    },
  );

  test('permissions the user took away are denied with a notice', () async {
    final s = service(
      const ['composer', 'library.delete.characters'],
      revoked: const {'composer', 'library.delete.characters'},
    );
    final composer = await call(s, 'composer.get');
    expect((composer['error'] as Map)['code'], 'permission_denied');
    final library = await call(s, 'characters.remove', ['nope']);
    expect((library['error'] as Map)['code'], 'permission_denied');
    expect(host.ui.consents, isEmpty);
    expect(host.denials, [
      'plugins_permission_name_composer',
      'plugins_consent_character_remove',
    ]);
    final plugin = _plugin(const ['composer'], revoked: const {'composer'});
    expect(plugin.allows('composer'), isFalse);
    // Still visible, so the call reaches the app and is refused there.
    expect(pluginMethodsFor(plugin), contains('composer.get'));
  });

  test('library and chats need their own permissions', () async {
    final none = service(const []);
    for (final m in ['characters.list', 'personas.get', 'chats.find']) {
      final out = await call(none, m, ['x']);
      expect((out['error'] as Map)['code'], 'permission_denied', reason: m);
    }
    // The open chat is part of `messages`, other chats of `chats.read`.
    final messages = service(const ['messages']);
    expect((await call(messages, 'chats.get', ['s1']))['ok'], true);
    final other = await call(messages, 'chats.get', ['elsewhere']);
    expect((other['error'] as Map)['code'], 'permission_denied');
    final context = await call(none, 'generate', [
      'hi',
      {'context': true},
    ]);
    expect((context['error'] as Map)['code'], 'permission_denied');
  });

  test(
    'lorebook coverage needs both library.read.lorebooks and messages',
    () async {
      expect(
        pluginMethodsFor(_plugin(const ['library.read.lorebooks'])),
        contains('lorebooks.coverage'),
      );
      expect(
        pluginMethodsFor(_plugin(const ['messages'])),
        isNot(contains('lorebooks.coverage')),
      );

      // The method's own permission is granted, but it also reads the chat's
      // messages, which the manifest must ask for too.
      final withoutMessages = service(const ['library.read.lorebooks']);
      final denied = await call(withoutMessages, 'lorebooks.coverage');
      expect((denied['error'] as Map)['code'], 'permission_denied');

      final both = service(const ['library.read.lorebooks', 'messages']);
      final out = await call(both, 'lorebooks.coverage');
      expect(out['ok'], isTrue, reason: '$out');
      final result = out['result'] as Map;
      expect(result['entries'], isA<List<Object?>>());
      expect(result['totalCandidates'], isA<int>());
      expect(result['activatedCount'], isA<int>());
      expect(result['cutOffCount'], isA<int>());
      expect((result['settings'] as Map)['searchType'], 'keyword');
      expect((result['settings'] as Map)['entryCap'], isA<int>());
    },
  );

  test('a plugin\'s text request shows up in the chat\'s requests', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // The test binding answers every HTTP request with a 400.
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await req.drain<void>();
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'role': 'assistant', 'content': 'pong'},
              'finish_reason': 'stop',
            },
          ],
        }),
      );
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));
    final captured = captureRequests();
    await container
        .read(apiConfigRepoProvider)
        .put(
          ApiConfig(
            id: 'api',
            name: 'Local',
            apiKey: 'k',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            model: 'm',
          ),
        );

    final out = await call(service(const ['generate']), 'generate', ['ping']);
    expect(out['result'], 'pong');
    final view = (await captured()).single;
    expect(view.row.stage, 'plugin.generate');
    expect(view.row.agentId, 'test.plugin');
    expect(view.messages.single['content'], 'ping');
    expect(view.transportOutcome?.kind, 'transport_succeeded');
    expect(view.responseText, contains('pong'));
  });

  test('generation runs on the connection its preset binds', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = null;

    // Two connections, answering so a call's target is readable from its
    // reply; each records the model the request carried.
    final models = <String>[];
    Future<HttpServer> serve(String reply) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        models.add((jsonDecode(body) as Map)['model']?.toString() ?? '');
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'role': 'assistant', 'content': reply},
                'finish_reason': 'stop',
              },
            ],
          }),
        );
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      return server;
    }

    final active = await serve('active');
    final bound = await serve('bound');
    final repo = container.read(apiConfigRepoProvider);
    for (final (id, server) in [('active', active), ('bound', bound)]) {
      await repo.put(
        ApiConfig(
          id: id,
          name: id,
          apiKey: 'k',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          model: 'm-$id',
        ),
      );
    }
    container.read(activeApiPresetIdProvider.notifier).state = 'active';

    final s = service(
      const ['generate'],
      settings: [
        {'type': 'apiPreset', 'key': 'summary', 'label': 'Summary'},
        {'type': 'apiPreset', 'key': 'replies', 'label': 'Replies'},
        {'type': 'imagePreset', 'key': 'photos', 'label': 'Photos'},
      ],
      config: {
        'summary': {'api': 'bound', 'model': 'shadow'},
      },
    );

    final summary = await call(s, 'generate', [
      'ping',
      {'preset': 'summary'},
    ]);
    expect(summary['result'], 'bound', reason: '$summary');
    // A preset left unset, and no preset at all, follow the chat.
    final replies = await call(s, 'generate', [
      'ping',
      {'preset': 'replies'},
    ]);
    expect(replies['result'], 'active', reason: '$replies');
    final plain = await call(s, 'generate', ['ping']);
    expect(plain['result'], 'active', reason: '$plain');
    expect(models, ['shadow', 'm-active', 'm-active']);

    // A name the manifest does not declare, or declares for images, is a
    // mistake the plugin hears about rather than a silent fallback.
    for (final name in ['missing', 'photos']) {
      final out = await call(s, 'generate', [
        'ping',
        {'preset': name},
      ]);
      expect((out['error'] as Map)['code'], 'unknown_preset', reason: name);
    }
    expect(models, hasLength(3));
  });

  test('preset settings parse and store their pick', () {
    final plugin = _plugin(
      const ['generate', 'images'],
      settings: [
        {
          'type': 'apiPreset',
          'key': 'summary',
          'label': 'Summary',
          'description': 'Cheap model is fine',
        },
        {'type': 'imagePreset', 'key': 'photos', 'label': 'Photos'},
      ],
      config: {
        'photos': {'provider': 'novelai', 'style': kPluginNoImageStyle},
      },
    );
    final fields = plugin.manifest.settings;
    expect(fields.map((f) => f.type), [
      PluginSettingType.apiPreset,
      PluginSettingType.imagePreset,
    ]);
    expect(fields.every((f) => f.storesValue), isTrue);
    final photos = PluginPresetValue.parse(plugin.config['photos']);
    expect(photos.provider, 'novelai');
    expect(photos.style, kPluginNoImageStyle);
    expect(photos.toJson(), {
      'provider': 'novelai',
      'style': kPluginNoImageStyle,
    });
    expect(PluginPresetValue.parse(null).toJson(), isEmpty);
    expect(
      () => parsePluginManifest({
        'format': 1,
        'id': 'x.y',
        'name': 'X',
        'version': '1.0.0',
        'contributes': {
          'settings': [
            {'type': 'apiPreset', 'label': 'No key'},
          ],
        },
      }),
      throwsA(isA<PluginManifestException>()),
    );
  });

  test('legacy "library" stands for every library and chat permission', () {
    final plugin = _plugin(const ['library']);
    for (final p in [
      'library.read.characters',
      'library.read.themes',
      'library.delete.characters',
      'chats.update',
    ]) {
      expect(plugin.allows(p), isTrue, reason: p);
    }
  });

  test('legacy "library.delete" stands for deleting every kind', () {
    final plugin = _plugin(const ['library.delete']);
    expect(plugin.manifest.permissions, PluginPermission.libraryDeletes);
  });

  test('legacy "library.read" stands for reading every kind', () {
    final plugin = _plugin(const ['library.read']);
    expect(plugin.manifest.permissions, PluginPermission.libraryReads);
    expect(plugin.allows('library.read'), isFalse);
  });

  test('library reading is allowed kind by kind', () async {
    final s = service(const ['library.read.personas']);
    final personas = await call(s, 'personas.list', []);
    expect(personas['ok'], isTrue, reason: '$personas');
    final characters = await call(s, 'characters.list', []);
    expect((characters['error'] as Map)['code'], 'permission_denied');
    expect(
      pluginMethodsFor(_plugin(const ['library.read.personas'])),
      allOf(contains('personas.list'), isNot(contains('characters.list'))),
    );
  });

  test('own and shared variables are separate permissions', () async {
    final own = service(const ['variables']);
    expect(
      (await call(own, 'variables.set', ['a', 1, 'global']))['ok'],
      isTrue,
    );
    final shared = await call(own, 'variables.set', ['a', 1, 'shared']);
    expect((shared['error'] as Map)['code'], 'permission_denied');

    final onlyShared = service(const ['variables.shared']);
    expect(
      (await call(onlyShared, 'variables.set', ['a', 1, 'shared']))['ok'],
      isTrue,
    );
    final chat = await call(onlyShared, 'variables.get', ['a']);
    expect((chat['error'] as Map)['code'], 'permission_denied');
    expect(
      pluginMethodsFor(_plugin(const ['variables.shared'])),
      contains('variables.get'),
    );
    expect(
      pluginMethodsFor(_plugin(const [])),
      isNot(contains('variables.get')),
    );
  });

  test(
    'chat variables: dotted paths, update merges, delete, sync push',
    () async {
      final s = service(const ['variables']);
      await call(s, 'variables.set', [
        'status',
        {'hp': 100, 'mp': 32},
        'chat',
      ]);
      await call(s, 'variables.update', [
        'status',
        {'hp': 70},
      ]);
      final hp = await call(s, 'variables.get', ['status.hp']);
      expect(hp['result'], 70);
      final all = await call(s, 'variables.list', ['chat']);
      expect(all['result'], {
        'status': {'hp': 70, 'mp': 32},
      });
      final removed = await call(s, 'variables.delete', ['status.mp']);
      expect(removed['ok'], true);
      expect(host.varPushes.last, 'test.plugin/chat:{"status":{"hp":70}}');
      // Stored in the session row, separate from block variables.
      final stored = await ChatRepo(db).getById('s1');
      expect(
        stored!.sessionVars[PluginVariableStore.chatKeyFor('test.plugin')],
        contains('"hp":70'),
      );
    },
  );

  test('global variables live outside the chat', () async {
    final s = service(const ['variables']);
    await call(s, 'variables.set', ['best', 3, 'global']);
    final chat = await call(s, 'variables.get', ['best']);
    final global = await call(s, 'variables.get', ['best', 'global']);
    expect(chat['result'], isNull);
    expect(global['result'], 3);
  });

  test('each plugin has its own variables; shared is common', () async {
    final a = service(const ['variables', 'variables.shared']);
    await call(a, 'variables.set', ['token', 'secret']);
    await call(a, 'variables.set', ['token', 'secret', 'global']);
    await call(a, 'variables.set', ['hello', 'all', 'shared']);
    final other = await host.variables.read('other.plugin', 'chat', 's1');
    final otherGlobal = await host.variables.read(
      'other.plugin',
      'global',
      null,
    );
    final shared = await host.variables.read('other.plugin', 'shared', null);
    expect(other, isEmpty);
    expect(otherGlobal, isEmpty);
    expect(shared, {'hello': 'all'});
  });

  test("a plugin's chat variables can be forgotten", () async {
    final s = service(const ['variables']);
    await call(s, 'variables.set', ['token', 'secret']);
    await host.variables.update('keep.plugin', 'chat', 's1', (r) => r['a'] = 1);
    await host.variables.forgetPlugin('test.plugin');
    expect(await host.variables.read('test.plugin', 'chat', 's1'), isEmpty);
    expect(await host.variables.read('keep.plugin', 'chat', 's1'), {'a': 1});
  });

  test('message variables are keyed by message and forgotten', () async {
    final s = service(const ['variables']);
    await s.dispatch({
      'pluginId': 'test.plugin',
      'method': 'variables.set',
      'params': ['seen', true, 'message'],
      'messageId': 'm3',
    });
    final read = await call(s, 'variables.get', [
      'seen',
      {'scope': 'message', 'id': 'm3'},
    ]);
    expect(read['result'], true);
    await host.variables.forgetMessages('s1', {'m3'});
    final after = await call(s, 'variables.get', [
      'seen',
      {'scope': 'message', 'id': 'm3'},
    ]);
    expect(after['result'], isNull);
  });

  test('composer goes through the host', () async {
    final s = service(const ['composer']);
    await call(s, 'composer.set', ['draft']);
    await call(s, 'composer.append', [' more']);
    expect((await call(s, 'composer.get'))['result'], 'draft more');
    final sent = await call(s, 'composer.send');
    expect(sent['result'], {'ok': true, 'text': 'draft more'});
  });

  test('commands pipe their output and check permissions', () async {
    final s = service(const ['variables']);
    final out = await call(s, 'commands.run', [
      '/setvar key=mood calm | /getvar mood | /echo now {{pipe}}',
    ]);
    expect(out['result'], 'now calm');
    expect(host.ui.toasts, ['now calm']);
    final denied = await call(s, 'commands.run', ['/send hi']);
    expect((denied['error'] as Map)['code'], 'permission_denied');
  });

  test('library writes ask first; "always" is remembered', () async {
    final s = service(const ['library.delete.characters']);
    host.ui.answer = PluginConsentAnswer.always;
    await call(s, 'characters.remove', ['nope']);
    await call(s, 'characters.remove', ['nope']);
    expect(host.ui.consents, [
      'Test:library.delete.characters:plugins_consent_character_remove',
    ]);
    expect(alwaysAllowed, ['test.plugin:library.delete.characters']);

    final granted = service(
      const ['library.delete.characters'],
      grants: const {'library.delete.characters'},
    );
    host.ui.consents.clear();
    await call(granted, 'characters.remove', ['nope']);
    expect(host.ui.consents, isEmpty);
  });

  test('a plugin regex asks first and keeps its display scope', () async {
    SharedPreferences.setMockInitialValues({});
    final s = service(const [
      'library.read.regex',
      'library.create.regex',
      'library.update.regex',
    ]);
    // What tavo_compat.js sends for a display-only Tavo / ST rule.
    final rule = {
      'name': 'engine',
      'regex': r'^([\s\S]*)$',
      'replacement': '\$1\n<script>run()</script>',
      'placement': [1, 2],
      'markdownOnly': true,
      'promptOnly': false,
      'runOnEdit': false,
    };
    host.ui.answer = PluginConsentAnswer.once;
    final created = await call(s, 'regex.create', [rule]);
    expect(created['ok'], isTrue);
    expect(host.ui.consents, [
      'Test:library.create.regex:plugins_consent_regex_create',
    ]);
    final id = created['result'];
    var stored = (await container.read(globalRegexProvider.future)).single;
    expect(stored.id, id);
    expect(stored.placement, [1, 2]);
    expect(stored.markdownOnly, isTrue);
    expect(stored.promptOnly, isFalse);

    // An old rule that ran on the prompt too is put right by an update.
    await container
        .read(globalRegexProvider.notifier)
        .updateRegex(stored.copyWith(markdownOnly: false));
    host.ui.answer = PluginConsentAnswer.always;
    final updated = await call(s, 'regex.update', [
      {'id': id, ...rule},
    ]);
    expect(updated['ok'], isTrue);
    stored = (await container.read(globalRegexProvider.future)).single;
    expect(stored.markdownOnly, isTrue);
    expect(host.ui.consents.last, endsWith('plugins_consent_regex_update'));

    // "Always" holds: the next update goes through without the sheet.
    await call(s, 'regex.update', [
      {'id': id, ...rule},
    ]);
    expect(host.ui.consents, hasLength(2));

    // Two at once both land.
    await Future.wait([
      call(s, 'regex.create', [
        {...rule, 'name': 'a'},
      ]),
      call(s, 'regex.create', [
        {...rule, 'name': 'b'},
      ]),
    ]);
    expect(
      (await container.read(globalRegexProvider.future)).map((r) => r.name),
      unorderedEquals(['engine', 'a', 'b']),
    );

    // Refused, nothing is added.
    final refused = service(const ['library.create.regex']);
    host.ui.answer = PluginConsentAnswer.deny;
    final out = await call(refused, 'regex.create', [rule]);
    expect((out['error'] as Map)['code'], 'permission_denied');
    expect(await container.read(globalRegexProvider.future), hasLength(3));
  });

  test('a denied plugin is not asked again', () async {
    final s = service(const ['library.delete.characters']);
    host.ui.answer = PluginConsentAnswer.deny;
    final first = await call(s, 'characters.remove', ['nope']);
    expect((first['error'] as Map)['code'], 'permission_denied');
    expect(host.denials, ['plugins_consent_character_remove:silent']);
    final again = await call(s, 'characters.remove', ['nope']);
    expect((again['error'] as Map)['code'], 'permission_denied');
    expect(host.ui.consents, hasLength(1));
    expect(host.denials.last, 'plugins_consent_character_remove');

    // A dismissed sheet only refuses this call.
    final dismissed = service(const ['library.update.personas']);
    host.ui.answer = null;
    final out = await call(dismissed, 'personas.update', [
      {'id': 'x'},
    ]);
    expect((out['error'] as Map)['code'], 'user_denied');
    // Noted, without telling the user what they just did.
    expect(host.denials.last, endsWith(':silent'));
  });

  test('the history notes what was let through and what was not', () async {
    final s = service(const ['variables']);
    await call(s, 'variables.get', ['a']);
    await call(s, 'variables.get', ['a', 'shared']);
    expect(host.grants, ['plugins_permission_name_variables']);
    expect(host.denials, ['plugins_permission_name_variables_shared']);

    host.ui.answer = PluginConsentAnswer.once;
    await call(service(const ['library.update.personas']), 'personas.update', [
      {'id': 'x'},
    ]);
    expect(host.grants.last, startsWith('plugins_consent_'));
  });

  test('storage holds what a browser would, and refuses more', () async {
    final s = service(const []);
    final big = 'я' * (4 * 1024 * 1024);
    final ok = await call(s, 'storage.set', [
      {'key': 'db', 'value': big},
    ]);
    expect(ok['ok'], isTrue, reason: '$ok');
    final over = await call(s, 'storage.set', [
      {'key': 'bak', 'value': big},
    ]);
    expect(over['ok'], isFalse);
    expect((await host.files('test.plugin').readStorage()).keys, ['db']);
  });

  test('global variables take a large value', () async {
    final s = service(const ['variables']);
    final big = 'x' * (3 * 1024 * 1024);
    final out = await call(s, 'variables.set', ['db', big, 'global']);
    expect(out['ok'], isTrue, reason: '$out');
    final chat = await call(s, 'variables.set', ['db', big]);
    expect(chat['ok'], isFalse);
  });

  test('files stay inside the plugin folder', () async {
    final s = service(const ['files']);
    final saved = await call(s, 'files.save', ['note.txt', 'hello']);
    expect(saved['result'], 'files/chat/note.txt');
    final loaded = await call(s, 'files.load', ['files/chat/note.txt']);
    expect(loaded['result'], 'hello');
    final escape = await call(s, 'files.save', ['../x.txt', 'bad']);
    expect((escape['error'] as Map)['code'], 'invalid_arguments');
    final listed = await call(s, 'files.list', [
      {'scope': 'chat'},
    ]);
    expect(
      ((listed['result'] as Map)['files'] as List).single['name'],
      'note.txt',
    );
  });

  test('files.list takes only the known scopes', () async {
    final s = service(const ['files']);
    for (final scope in [temp.path, '../..', 'chat/..']) {
      final out = await call(s, 'files.list', [
        {'scope': scope},
      ]);
      expect((out['error'] as Map)['code'], 'invalid_arguments', reason: scope);
    }
  });

  test(
    'downloads reach loopback, but not the local network, unless allowed',
    () async {
      // Loopback is this device; nothing listens on the port, so the download
      // fails as a connection, not as a refused host.
      final s = service(const ['files', 'network']);
      for (final url in [
        'http://127.0.0.1:9/x',
        'http://localhost/x',
        'http://[::1]/x',
      ]) {
        final out = await call(s, 'files.save', ['a.txt', url]);
        expect(
          (out['error'] as Map)['code'],
          isNot('permission_denied'),
          reason: url,
        );
      }
      for (final url in ['http://192.168.1.1/x', 'http://printer.local/x']) {
        final out = await call(s, 'files.save', ['a.txt', url]);
        expect((out['error'] as Map)['code'], 'permission_denied', reason: url);
      }
      expect(host.network, contains('127.0.0.1:ok'));
      expect(host.network, contains('192.168.1.1:blocked'));
      expect(host.network, contains('printer.local:blocked'));
    },
  );

  test('local addresses are told apart from public ones', () {
    for (final a in [
      '127.0.0.1',
      '10.1.2.3',
      '172.16.0.1',
      '192.168.0.1',
      '169.254.1.1',
      '100.64.0.1',
      '0.0.0.0',
      '::1',
      'fd00::1',
      'fe80::1',
      '::ffff:192.168.0.1',
    ]) {
      expect(isLocalNetworkAddress(InternetAddress(a)), isTrue, reason: a);
    }
    for (final a in ['8.8.8.8', '172.32.0.1', '2001:4860:4860::8888']) {
      expect(isLocalNetworkAddress(InternetAddress(a)), isFalse, reason: a);
    }
  });

  test('storage shim persists per plugin', () async {
    final s = service(const []);
    await call(s, 'storage.set', {'key': 'a', 'value': '1'});
    await call(s, 'storage.set', {'key': 'b', 'value': '2'});
    await call(s, 'storage.remove', {'key': 'a'});
    expect(await host.files('test.plugin').readStorage(), {'b': '2'});
  });

  test('downloads through the app follow the internet setting', () async {
    final s = service(const ['files']);
    final out = await call(s, 'files.save', [
      'a.txt',
      'https://example.com/a.txt',
    ]);
    expect((out['error'] as Map)['code'], 'permission_denied');
    expect(host.network, ['example.com:blocked']);

    final listed = _plugin(
      const ['network'],
      networkHosts: const {'*.cdn.net', 'api.io'},
    );
    expect(listed.allowsHost('img.cdn.net'), isTrue);
    expect(listed.allowsHost('cdn.net'), isFalse);
    expect(listed.allowsHost('api.io'), isTrue);
    expect(listed.allowsHost('evil.io'), isFalse);
    expect(_plugin(const ['network']).allowsHost('anything.org'), isTrue);

    // The manifest's hosts are on in the listed mode until switched off.
    final declared = _plugin(
      const ['network'],
      hosts: const ['api.io', '*.cdn.net'],
      networkHosts: const {'extra.org'},
      blockedHosts: const {'api.io'},
    );
    expect(declared.allowedHosts, {'*.cdn.net', 'extra.org'});
    expect(declared.allowsHost('img.cdn.net'), isTrue);
    expect(declared.allowsHost('extra.org'), isTrue);
    expect(declared.allowsHost('api.io'), isFalse);
    expect(
      _plugin(
        const ['network'],
        hosts: const ['api.io'],
        networkHosts: const {},
      ).allowsHost('api.io'),
      isTrue,
    );
    // Any host ignores the switches.
    expect(
      _plugin(
        const ['network'],
        hosts: const ['api.io'],
        blockedHosts: const {'api.io'},
      ).allowsHost('api.io'),
      isTrue,
    );
    expect(
      _plugin(const ['network'], revoked: const {'network'}).allowsHost('a.io'),
      isFalse,
    );
  });

  group('requests through the app', () {
    late HttpServer server;
    late String base;
    final seen = <String>[];

    setUp(() async {
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((r) async {
        final body = await utf8.decodeStream(r);
        seen.add(
          '${r.method} ${r.uri.path} '
          'auth=${r.headers.value('authorization')} '
          'cookie=${r.headers.value('cookie')} '
          'type=${r.headers.value('content-type')} body=$body',
        );
        final res = r.response;
        switch (r.uri.path) {
          case '/echo':
            res.headers.set('x-reply', 'yes');
            res.headers.add('set-cookie', 'a=1');
            res.write('{"got":${jsonEncode(body)}}');
          case '/see-other':
            res.statusCode = 303;
            res.headers.set('location', '/echo');
          case '/elsewhere':
            res.statusCode = 307;
            res.headers.set('location', 'http://localhost:${server.port}/echo');
          case '/slow':
            await Future<void>.delayed(const Duration(seconds: 2));
            res.write('late');
          default:
            res.statusCode = 404;
        }
        await res.close();
      });
    });

    tearDown(() => server.close(force: true));

    Future<Map<String, dynamic>> fetch(
      PluginBridgeService s,
      String path, [
      Map<String, Object?> init = const {},
    ]) => call(s, 'net.fetch', ['$base$path', init]);

    test('sends what the plugin gives and returns the reply', () async {
      final s = service(const ['network'], localNetwork: true);
      final out = await fetch(s, '/echo', {
        'method': 'POST',
        'headers': [
          ['Content-Type', 'application/json'],
          ['Authorization', 'Bearer k'],
          ['Cookie', 'stolen=1'],
        ],
        'body': base64Encode(utf8.encode('{"a":1}')),
      });
      final result = out['result'] as Map;
      expect(result['status'], 200);
      expect(
        utf8.decode(base64Decode(result['body'] as String)),
        contains('a'),
      );
      final headers = {
        for (final h in result['headers'] as List) (h as List)[0]: h[1],
      };
      expect(headers['x-reply'], 'yes');
      expect(headers.containsKey('set-cookie'), isFalse);
      expect(seen.single, startsWith('POST /echo auth=Bearer k cookie=null'));
      expect(seen.single, contains('type=application/json'));
      expect(host.network, ['127.0.0.1:ok']);
    });

    test(
      'each request shows in the chat\'s requests, secrets hidden',
      () async {
        final captured = captureRequests();
        final s = service(const ['network'], localNetwork: true);
        await fetch(s, '/echo?key=secret&q=1', {
          'method': 'POST',
          'headers': [
            ['Content-Type', 'application/json'],
            ['Authorization', 'Bearer k'],
          ],
          'body': base64Encode(
            utf8.encode(
              jsonEncode({
                'model': 'gpt',
                'messages': [
                  {'role': 'user', 'content': 'hi'},
                ],
              }),
            ),
          ),
        });
        await fetch(s, '/missing');
        final views = await captured();
        expect(views, hasLength(2));
        final missing = views.first;
        expect(missing.row.agentId, 'test.plugin · GET 127.0.0.1/missing');
        expect(missing.transportOutcome?.kind, 'transport_failed');
        expect(missing.transportOutcome?.statusCode, 404);
        final echo = views.last;
        expect(echo.row.stage, 'plugin.net');
        expect(echo.request['model'], 'gpt');
        expect(echo.request['method'], 'POST');
        expect(
          echo.request['url'],
          contains('key=%E2%80%A2%E2%80%A2%E2%80%A2'),
        );
        expect(echo.request['url'], contains('q=1'));
        expect((echo.request['headers'] as Map)['authorization'], '•••');
        expect(echo.messages.single['content'], 'hi');
        expect(echo.responseText, contains('"got"'));
      },
    );

    test('requests a frame reports show up too', () async {
      final captured = captureRequests();
      recordFramePluginRequest('test.plugin', 's1', {
        'phase': 'start',
        'id': 'f-1',
        'via': 'fetch',
        'method': 'post',
        'url': 'https://api.example.com/v1/images',
        'headers': [
          ['x-api-key', 'secret'],
        ],
        'body': '{"prompt":"a cat"}',
      });
      recordFramePluginRequest('test.plugin', 's1', {
        'phase': 'end',
        'id': 'f-1',
        'status': 500,
        'body': 'oops',
      });
      final view = (await captured()).single;
      expect(view.row.agentId, 'test.plugin · POST api.example.com/v1/images');
      expect(view.request['via'], 'fetch');
      expect((view.request['headers'] as Map)['x-api-key'], '•••');
      expect(view.messages.single, {'role': 'prompt', 'content': 'a cat'});
      expect(view.transportOutcome?.status, 'http_5xx');
      expect(view.responseText, 'oops');
    });

    test('downloads the app makes for a plugin show up too', () async {
      final captured = captureRequests();
      final s = service(const ['network', 'files'], localNetwork: true);
      final saved = await call(s, 'files.save', ['a.json', '$base/echo']);
      expect(saved['ok'], true);
      final missing = await call(s, 'files.save', ['b.json', '$base/none']);
      expect(missing['ok'], false);
      final views = await captured();
      expect(views, hasLength(2));
      expect(views.last.request['via'], 'download');
      expect(views.last.responseText, '[text/plain, 10 bytes]');
      expect(views.first.transportOutcome?.kind, 'transport_failed');
      expect(views.first.responseError, contains('HTTP 404'));
    });

    test('redirects are checked and followed as a browser would', () async {
      final s = service(const ['network'], localNetwork: true);
      var out = await fetch(s, '/see-other', {
        'method': 'POST',
        'headers': [
          ['content-type', 'text/plain'],
        ],
        'body': base64Encode(utf8.encode('x')),
      });
      expect((out['result'] as Map)['redirected'], isTrue);
      expect(seen.last, 'GET /echo auth=null cookie=null type=null body=');

      out = await fetch(s, '/elsewhere', {
        'headers': [
          ['authorization', 'Bearer k'],
        ],
      });
      expect((out['result'] as Map)['status'], 200);
      expect(seen.last, startsWith('GET /echo auth=null'));
      expect(host.network, contains('localhost:ok'));
    });

    test('follows the internet and local network settings', () async {
      // Loopback works without the local network switch.
      var out = await fetch(service(const ['network']), '/echo');
      expect(out['ok'], isTrue);
      expect(host.network, ['127.0.0.1:ok']);
      // A private address is the local network, and needs the switch.
      out = await call(service(const ['network']), 'net.fetch', [
        'https://192.168.0.1/x',
      ]);
      expect((out['error'] as Map)['code'], 'permission_denied');
      expect(host.network, contains('192.168.0.1:blocked'));
      // Without the network permission nothing is reached at all.
      seen.clear();
      out = await fetch(service(const []), '/echo');
      expect((out['error'] as Map)['code'], 'permission_denied');
      expect(seen, isEmpty);
    });

    test('a request can be aborted or time out', () async {
      final s = service(const ['network'], localNetwork: true);
      final pending = fetch(s, '/slow', {'id': 'r1'});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await call(s, 'net.abort', ['r1']);
      expect(((await pending)['error'] as Map)['code'], 'aborted');
      final out = await fetch(s, '/slow', {'timeout': 200});
      expect((out['error'] as Map)['code'], 'timeout');
    });
  });

  test('message diff reports added, updated and deleted', () {
    final before = pluginMessageSignatures(session.messages);
    final after = [
      session.messages[0].copyWith(content: 'Hi!'),
      session.messages[2],
      const ChatMessage(id: 'm4', role: 'user', content: 'New'),
    ];
    final changes = diffPluginMessages(before, after);
    expect(changes.map((c) => '${c.change}:${c.id}'), [
      'deleted:m2',
      'updated:m1',
      'added:m4',
    ]);
  });

  test('the host page opens a frame at its package address', () async {
    await pluginPackageServer.start((id, path) async => null);
    addTearDown(pluginPackageServer.stop);
    final s = service([]);
    final out = await call(s, 'frames.open', ['ui/panel.html', '<p>doc</p>']);
    final url = Uri.parse(out['result'] as String);
    expect(url.path, '/plugins/test.plugin/ui/panel.html');
    expect(pluginPackageServer.isFrameUrl(url), isTrue);
    expect(pluginMethodsFor(_plugin([])), isNot(contains('frames.open')));
  });

  test('a chat lists every lorebook that applies to it, as in Tavo', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await LorebookRepo(db).putAll(const [
      Lorebook(
        id: 'card',
        name: 'Card book',
        enabled: false,
        activationScope: 'character',
        activationTargetId: 'char',
      ),
      Lorebook(id: 'world', name: 'Global book'),
      Lorebook(id: 'mine', name: 'Chat book', enabled: false),
      Lorebook(id: 'other', name: 'Off book', enabled: false),
    ]);
    await container.read(lorebooksProvider.future);
    final s = service(const ['messages']);

    Future<List<String>> listed() async {
      final chat = await call(s, 'chats.get', ['s1']);
      expect(chat['ok'], isTrue, reason: '$chat');
      return [
        for (final b in (chat['result'] as Map)['lorebooks'] as List)
          (b as Map)['id'] as String,
      ];
    }

    expect(await listed(), unorderedEquals(['card', 'world']));

    // A plugin attaches a book the way Tavo's docs show: push, then update.
    final update = await call(s, 'chats.update', [
      {
        'id': 's1',
        'lorebooks': [
          {'id': 'card'},
          {'id': 'world'},
          {'id': 'mine'},
        ],
      },
    ]);
    expect(update['ok'], isTrue, reason: '$update');
    expect(container.read(lorebookActivationsProvider).chat['s1'], ['mine']);
    expect(await listed(), unorderedEquals(['card', 'world', 'mine']));

    // Clearing the list detaches the chat's own books only.
    await call(s, 'chats.update', [
      {'id': 's1', 'lorebooks': <Object>[]},
    ]);
    expect(container.read(lorebookActivationsProvider).chat, isEmpty);
    expect(await listed(), unorderedEquals(['card', 'world']));
  });

  test('a chat lists its lorebooks before the books were loaded', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await LorebookRepo(
      db,
    ).putAll(const [Lorebook(id: 'world', name: 'Global book')]);
    final s = service(const ['messages']);
    final chat = await call(s, 'chats.get', ['s1']);
    expect(chat['ok'], isTrue, reason: '$chat');
    expect(
      [
        for (final b in (chat['result'] as Map)['lorebooks'] as List)
          (b as Map)['id'] as String,
      ],
      ['world'],
    );
  });

  test(
    'a chat book attached in the app survives a write-back and detaches',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await LorebookRepo(db).putAll(const [
        Lorebook(
          id: 'ui',
          name: 'Chat book',
          enabled: false,
          activationScope: 'chat',
          activationTargetId: 's1',
        ),
        Lorebook(
          id: 'shared',
          name: 'Shared book',
          enabled: false,
          activationScope: 'chat',
          activationTargetId: 's1',
        ),
        Lorebook(id: 'world', name: 'Global book'),
      ]);
      await container.read(lorebooksProvider.future);
      container
          .read(lorebookActivationsProvider.notifier)
          .state = const LorebookActivations(
        character: {
          'char': ['shared'],
        },
        chat: {
          's1': ['ui', 'shared'],
        },
      );
      final s = service(const ['messages']);

      Future<List<String>> listed() async {
        final chat = await call(s, 'chats.get', ['s1']);
        expect(chat['ok'], isTrue, reason: '$chat');
        return [
          for (final b in (chat['result'] as Map)['lorebooks'] as List)
            (b as Map)['id'] as String,
        ];
      }

      expect(await listed(), unorderedEquals(['ui', 'shared', 'world']));

      // A Tavo plugin writes back the whole list it read.
      final update = await call(s, 'chats.update', [
        {
          'id': 's1',
          'lorebooks': [
            {'id': 'ui'},
            {'id': 'shared'},
            {'id': 'world'},
          ],
        },
      ]);
      expect(update['ok'], isTrue, reason: '$update');
      expect(container.read(lorebookActivationsProvider).chat['s1'], [
        'ui',
        'shared',
      ]);

      // Clearing the list detaches them even though the books are chat-scoped:
      // the one with no other link goes global, the character-bound one keeps
      // pointing at the character.
      await call(s, 'chats.update', [
        {'id': 's1', 'lorebooks': <Object>[]},
      ]);
      expect(container.read(lorebookActivationsProvider).chat, isEmpty);
      expect(await listed(), unorderedEquals(['shared', 'world']));
      final repo = LorebookRepo(db);
      final ui = await repo.getById('ui');
      expect(ui?.activationScope, 'global');
      expect(ui?.activationTargetId, isNull);
      final shared = await repo.getById('shared');
      expect(shared?.activationScope, 'character');
      expect(shared?.activationTargetId, 'char');
    },
  );

  test(
    'a lorebook load failure is reported instead of an empty list',
    () async {
      final c = ProviderContainer(
        overrides: [
          appDbProvider.overrideWithValue(db),
          lorebookRepoProvider.overrideWith((ref) => _FailingLorebookRepo(db)),
        ],
      );
      addTearDown(c.dispose);
      final s = serviceFor(hostFor(c));
      final out = await call(s, 'chats.get', ['s1']);
      expect(out['ok'], isFalse, reason: '$out');
      expect((out['error'] as Map)['code'], 'operation_failed');
    },
  );

  test(
    'detaching a chat book rebinds its mirror before publishing the map',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await LorebookRepo(db).putAll(const [
        Lorebook(
          id: 'ui',
          name: 'Chat book',
          enabled: false,
          activationScope: 'chat',
          activationTargetId: 's1',
        ),
      ]);
      late ProviderContainer c;
      var chatWhenMirrorWritten = <String, List<String>>{};
      c = ProviderContainer(
        overrides: [
          appDbProvider.overrideWithValue(db),
          lorebookRepoProvider.overrideWith(
            (ref) => _RecordingLorebookRepo(db, () {
              chatWhenMirrorWritten = {
                for (final e
                    in c.read(lorebookActivationsProvider).chat.entries)
                  e.key: List<String>.from(e.value),
              };
            }),
          ),
        ],
      );
      addTearDown(c.dispose);
      await c.read(lorebooksProvider.future);
      c
          .read(lorebookActivationsProvider.notifier)
          .state = const LorebookActivations(
        chat: {
          's1': ['ui'],
        },
      );
      final s = serviceFor(hostFor(c));
      final update = await call(s, 'chats.update', [
        {'id': 's1', 'lorebooks': <Object>[]},
      ]);
      expect(update['ok'], isTrue, reason: '$update');
      // The mirror is written while the old attachment is still published,
      // and the map changes only after the mirror is no longer stale.
      expect(chatWhenMirrorWritten['s1'], ['ui']);
      expect(c.read(lorebookActivationsProvider).chat, isEmpty);
    },
  );

  test('links changed while a chat book is detached are kept', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await LorebookRepo(db).putAll(const [
      Lorebook(
        id: 'ui',
        name: 'Chat book',
        enabled: false,
        activationScope: 'chat',
        activationTargetId: 's1',
      ),
    ]);
    late ProviderContainer c;
    c = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        lorebookRepoProvider.overrideWith(
          (ref) => _RecordingLorebookRepo(db, () {
            // The user links books while the mirror is being written.
            c
                .read(lorebookActivationsProvider.notifier)
                .state = const LorebookActivations(
              character: {
                'other': ['x'],
              },
              chat: {
                's1': ['ui', 'late'],
                's2': ['y'],
              },
            );
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    await c.read(lorebooksProvider.future);
    c
        .read(lorebookActivationsProvider.notifier)
        .state = const LorebookActivations(
      chat: {
        's1': ['ui'],
      },
    );
    final update = await call(serviceFor(hostFor(c)), 'chats.update', [
      {'id': 's1', 'lorebooks': <Object>[]},
    ]);
    expect(update['ok'], isTrue, reason: '$update');
    final links = c.read(lorebookActivationsProvider);
    expect(links.character, {
      'other': ['x'],
    });
    expect(links.chat, {
      's1': ['late'],
      's2': ['y'],
    });
  });

  test('unreadable lorebooks can be left out of a chat', () async {
    final c = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        lorebookRepoProvider.overrideWith((ref) => _FailingLorebookRepo(db)),
      ],
    );
    addTearDown(c.dispose);
    final session = (await ChatRepo(db).getById('s1'))!;
    final chat = await chatJson(
      hostFor(c),
      session,
      skipUnreadableLorebooks: true,
    );
    expect(chat['id'], 's1');
    expect(chat.containsKey('lorebooks'), isFalse);
  });

  group('Tavo plugins share the chat\'s and the app\'s variables', () {
    late Map<String, String> appGlobals;

    /// A bridge for the Tavo plugins `a.tavo` and `b.tavo` and the Glaze
    /// plugin `test.plugin`, over a store that keeps the app's globals in
    /// [appGlobals].
    PluginBridgeService tavoService() {
      appGlobals = {};
      host = _FakeHost(
        container.read(pluginRefProvider),
        PluginVariableStore(
          chatRepo: ChatRepo(db),
          globalFile: (id) => File('${temp.path}/$id/variables.json'),
          sharedFile: File('${temp.path}/shared.json'),
          readAppGlobals: () => appGlobals,
          writeAppGlobals: (vars) => appGlobals = vars,
        ),
        temp.path,
      );
      final plugins = {
        for (final id in ['a.tavo', 'b.tavo'])
          id: _plugin(const ['variables'], id: id, compat: 'tavo'),
        'test.plugin': _plugin(const ['variables']),
      };
      return PluginBridgeService(
        host: host,
        pluginById: (id) => plugins[id],
        pluginName: (p) => 'Test',
        text: (key) => key,
        onAlwaysAllow: (id, permission) async {},
        onDeny: (id, permission) async {},
      );
    }

    test(
      'chat: one set per chat, read by other Tavo plugins and {{getvar}}',
      () async {
        final s = tavoService();
        await ChatRepo(db).updateSessionVarsJson(
          's1',
          (vars) => vars
            ..['sessionName'] = 'Mine'
            ..['__historyAnchor'] = 'm1',
        );
        expect(
          (await call(s, 'variables.set', [
            'pwr_now',
            {'room': 'Kitchen'},
          ], 'a.tavo'))['ok'],
          true,
        );
        await call(s, 'variables.set', ['mood', 'calm'], 'a.tavo');

        // The other Tavo plugin sees it, paths included.
        final room = await call(s, 'variables.get', ['pwr_now.room'], 'b.tavo');
        expect(room['result'], 'Kitchen');
        final all = await call(s, 'variables.list', [], 'b.tavo');
        expect(all['result'], {
          'pwr_now': {'room': 'Kitchen'},
          'mood': 'calm',
        });

        // A Glaze plugin keeps its own variables.
        final own = await call(s, 'variables.get', ['mood'], 'test.plugin');
        expect(own['result'], isNull);

        // They are the chat's own variables, which the prompt reads.
        final stored = (await ChatRepo(db).getById('s1'))!;
        expect(stored.sessionVars['mood'], 'calm');
        expect(stored.sessionVars['pwr_now'], '{"room":"Kitchen"}');
        expect(stored.sessionVars['sessionName'], 'Mine');
        final prompt = replaceMacros(
          '{{getvar::mood}} {{getvar::pwr_now}}',
          MacroContext(
            charName: 'C',
            charId: 'char',
            sessionId: 's1',
            sessionVars: stored.sessionVars,
          ),
        );
        expect(prompt.text, 'calm {"room":"Kitchen"}');

        // Every Tavo plugin's frames follow.
        expect(host.varPushes.last, startsWith('*/chat:'));
      },
    );

    test('chat: the app\'s own entries are not variables', () async {
      final s = tavoService();
      await ChatRepo(
        db,
      ).updateSessionVarsJson('s1', (vars) => vars..['sessionName'] = 'Mine');
      final list = await call(s, 'variables.list', [], 'a.tavo');
      expect(list['result'], isEmpty);
      for (final name in ['sessionName', '__historyAnchor']) {
        final r = await call(s, 'variables.set', [name, 'x'], 'a.tavo');
        expect(r['ok'], false, reason: name);
      }
      expect(
        (await ChatRepo(db).getById('s1'))!.sessionVars['sessionName'],
        'Mine',
      );
    });

    test(
      'chat: a value {{setvar}} replaced reads as the text it now is',
      () async {
        final s = tavoService();
        await call(s, 'variables.set', ['hp', 10], 'a.tavo');
        expect(
          (await call(s, 'variables.get', ['hp'], 'b.tavo'))['result'],
          10,
        );
        await ChatRepo(
          db,
        ).updateSessionVarsJson('s1', (vars) => vars..['hp'] = 'low');
        expect(
          (await call(s, 'variables.get', ['hp'], 'b.tavo'))['result'],
          'low',
        );
        await call(s, 'variables.delete', ['hp'], 'a.tavo');
        final stored = (await ChatRepo(db).getById('s1'))!.sessionVars;
        expect(stored.containsKey('hp'), false);
        expect(stored.containsKey(kSharedVariableTypesKey), false);
      },
    );

    test(
      'global: the app\'s global variables, read by {{getglobalvar}}',
      () async {
        final s = tavoService();
        await call(s, 'variables.set', ['best', 3, 'global'], 'a.tavo');
        expect(appGlobals['best'], '3');
        final best = await call(s, 'variables.get', [
          'best',
          'global',
        ], 'b.tavo');
        expect(best['result'], 3);
        final mine = await call(s, 'variables.get', [
          'best',
          'global',
        ], 'test.plugin');
        expect(mine['result'], isNull);
        expect(host.varPushes.last, '*/global:{"best":3}');
      },
    );
  });
}
