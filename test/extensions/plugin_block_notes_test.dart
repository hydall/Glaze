import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport_request.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/active_regex_provider.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/block_context_item.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_llm_runner.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:glaze_flutter/features/extensions/services/plugin_block_notes.dart';
import 'package:glaze_flutter/features/plugins/models/installed_plugin.dart';
import 'package:glaze_flutter/features/plugins/services/plugin_manifest_parser.dart';
import 'package:glaze_flutter/features/plugins/providers/plugin_library_provider.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

const _note = 'Mira — red dress, Setting — kitchen';
const _vars = {
  'extblocks_pusya_wardrobe': _note,
  'pwr_key': 'secret',
  'extblocks_gone_plugin': 'left by a removed plugin',
};
const _messages = [ChatMessage(id: 'm1', role: 'assistant', content: 'Hi')];

/// A block with the original extension's own context list.
const _imported = BlockConfig(
  id: 'b',
  name: 'b',
  prompt: 'Draw the scene',
  template: '',
  context: [
    BlockContextItem(
      id: 'i',
      type: ContextItemType.lastMessages,
      messagesCount: 2,
    ),
  ],
);

class _Transport implements ChatTransport {
  final requests = <ChatTransportRequest>[];

  @override
  Future<void> stream({
    required ChatTransportRequest request,
    CancelToken? cancelToken,
    ChatTransportOnUpdate? onUpdate,
    ChatTransportOnComplete? onComplete,
    ChatTransportOnError? onError,
  }) async {
    requests.add(request);
    onComplete?.call('<b>ok</b>', null);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    required String endpoint,
    required String apiKey,
  }) async => const [];
}

class _Apis extends ApiListNotifier {
  @override
  Future<List<ApiConfig>> build() async => const [
    ApiConfig(
      id: 'api',
      name: 'test',
      endpoint: 'https://example.test',
      apiKey: 'k',
      model: 'm',
    ),
  ];
}

InstalledPlugin _wardrobe({List<String> permissions = const ['variables']}) =>
    InstalledPlugin(
      manifest: parsePluginManifest({
        'format': 1,
        'id': 'pusya.wardrobe',
        'compat': 'tavo',
        'name': 'Wardrobe',
        'version': '1.0.0',
        'permissions': permissions,
      }),
      directory: '',
      enabled: true,
      installedAt: 0,
    );

Future<String> _sent(
  BlockConfig block, {
  required List<InstalledPlugin> plugins,
  Map<String, String> vars = _vars,
  List<BlockConfig> group = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final transport = _Transport();
  final container = ProviderContainer(
    overrides: [
      appDbProvider.overrideWithValue(db),
      apiListProvider.overrideWith(_Apis.new),
      activeRegexesProvider.overrideWith((ref) async => const []),
      enabledPluginsProvider.overrideWithValue(plugins),
      infoBlockServiceProvider.overrideWith(
        (ref) => InfoBlockService(
          ref,
          llmRunner: BlockLlmRunner(transportPicker: (_) => transport),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final result = await container
      .read(infoBlockServiceProvider)
      .generateSingleBlockContent(
        sessionId: 's1',
        messageId: 'm1',
        messages: _messages,
        blockConfig: block,
        character: null,
        persona: null,
        previousOutput: null,
        sessionVars: vars,
        contextPolicy: block.contextPolicy,
        cancelToken: CancelToken(),
        group: group,
      );
  expect(result.error, isNull);
  return transport.requests.single.messages
      .map((m) => '${m['content']}')
      .join('\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the variable is named after the plugin', () {
    expect(
      pluginBlockNoteVariable('pusya.wardrobe'),
      'extblocks_pusya_wardrobe',
    );
  });

  test('a long text is cut', () {
    final text = pluginBlockNotes(
      {'extblocks_p': 'я' * (kPluginBlockNoteMaxLength + 50)},
      ['p'],
    );
    expect('я'.allMatches(text), hasLength(kPluginBlockNoteMaxLength));
  });

  test('an imported block gets the text and nothing else', () async {
    final sent = await _sent(_imported, plugins: [_wardrobe()]);
    expect(sent, contains(_note));
    expect(sent, contains('Draw the scene'));
    expect(sent, isNot(contains('secret')));
    expect(sent, isNot(contains('removed plugin')));
  });

  test('so does a block without a context list', () async {
    const block = BlockConfig(id: 'b', name: 'b', prompt: 'Stats');
    expect(await _sent(block, plugins: [_wardrobe()]), contains(_note));
  });

  test('blocks sharing one request get it once', () async {
    final group = [_imported.copyWith(template: '<b></b>')];
    final sent = await _sent(
      group.first,
      plugins: [_wardrobe()],
      group: [
        group.first,
        group.first.copyWith(id: 'c', name: 'c'),
      ],
    );
    expect(_note.allMatches(sent), hasLength(1));
  });

  test('a plugin that is off or not allowed tells nothing', () async {
    final without = await _sent(_imported, plugins: const [], vars: const {});
    expect(await _sent(_imported, plugins: const []), without);
    expect(
      await _sent(_imported, plugins: [_wardrobe(permissions: const [])]),
      without,
    );
  });
}
