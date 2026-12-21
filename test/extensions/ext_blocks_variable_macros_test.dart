import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/info_blocks_repository.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport_request.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/active_selection_provider.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/extension_preset.dart';
import 'package:glaze_flutter/features/extensions/models/extensions_settings.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/providers/extension_presets_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/extensions_settings_provider.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_context.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_llm_runner.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/script_block_handler.dart';
import 'package:glaze_flutter/features/extensions/services/ext_blocks_script_api.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:glaze_flutter/features/extensions/services/rewrite/rewrite_service.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

const _charId = 'c1';
const _sessionId = 's1';
const _messageId = 'm1';
const _sessionVars = {'room': 'Kitchen'};
const _globalVars = {'day': '3'};

const _character = Character(id: _charId, name: 'Mira');

const _messages = [
  ChatMessage(id: _messageId, role: 'assistant', content: 'Hi'),
];

InfoBlock _placeholder() => const InfoBlock(
  id: 'row',
  sessionId: _sessionId,
  messageId: _messageId,
  blockId: 'b',
  blockName: 'b',
  blockType: 'script',
  content: '',
  createdAt: 0,
);

/// A chat that only has to answer "which session is open, with which
/// variables" — the block entry points read exactly that before they build
/// their prompt.
class _StubChat extends ChatNotifier {
  _StubChat(super.arg);

  @override
  Future<ChatState> build() async => const ChatState(
    session: ChatSession(
      id: _sessionId,
      characterId: _charId,
      sessionIndex: 0,
      messages: _messages,
      sessionVars: _sessionVars,
    ),
  );
}

class _CapturingTransport implements ChatTransport {
  _CapturingTransport(this.reply);

  final String reply;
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
    onComplete?.call(reply, null);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    required String endpoint,
    required String apiKey,
  }) async => const [];
}

class _FixedApiList extends ApiListNotifier {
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

/// The [Ref] a handler built outside a provider needs.
class _RefHolder {
  static Ref of(ProviderContainer container) {
    late Ref ref;
    final probe = Provider<int>((r) {
      ref = r;
      return 0;
    });
    container.read(probe);
    return ref;
  }
}

Future<({ProviderContainer container, _CapturingTransport transport})> _setup(
  String reply,
) async {
  SharedPreferences.setMockInitialValues({});
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final transport = _CapturingTransport(reply);
  final container = ProviderContainer(
    overrides: [
      appDbProvider.overrideWithValue(db),
      apiListProvider.overrideWith(_FixedApiList.new),
      activeRegexesProvider.overrideWith((ref) async => const []),
      chatProvider(_charId).overrideWith(() => _StubChat(_charId)),
      characterByIdProvider(_charId).overrideWith((ref) => _character),
      infoBlockServiceProvider.overrideWith(
        (ref) => InfoBlockService(
          ref,
          llmRunner: BlockLlmRunner(transportPicker: (_) => transport),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(globalVarsProvider.notifier).state = _globalVars;
  await container.read(chatProvider(_charId).future);
  return (container: container, transport: transport);
}

String _sentText(_CapturingTransport transport) =>
    transport.requests.single.messages.map((m) => '${m['content']}').join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a script block prompt reads the chat and app variables', () async {
    final (:container, :transport) = await _setup('<b>\nok\n</b>');
    const block = BlockConfig(
      id: 'b',
      name: 'b',
      type: BlockType.script,
      prompt: 'Room {{getvar::room}}, day {{getglobalvar::day}}',
      template: '<b>\n\n</b>',
    );
    final context = BlockContext(
      charId: _charId,
      sessionId: _sessionId,
      messageId: _messageId,
      swipeId: 0,
      messages: _messages,
      blockConfig: block,
      preset: null,
      character: _character,
      persona: null,
      previousOutput: null,
      cancelToken: CancelToken(),
      placeholderId: 'row',
      placeholder: _placeholder(),
    );
    final handler = ScriptBlockHandler(
      ref: _RefHolder.of(container),
      repo: InfoBlocksRepository(container.read(appDbProvider)),
      infoBlockService: container.read(infoBlockServiceProvider),
      markBlockError: ({required context, required errorMessage}) async =>
          context.placeholder,
      refreshPanelForMessage: (_, _, _, _, _) {},
      makeStreamHandler:
          ({
            required blockConfig,
            required charId,
            required sessionId,
            required messageId,
            required placeholder,
          }) => null,
      publishStreamingBlockContent:
          ({
            required charId,
            required sessionId,
            required messageId,
            required placeholder,
            required content,
            bool force = false,
          }) {},
      executeJsScript:
          ({required context, required script, panelContentBuilder}) async =>
              context.placeholder,
    );

    await handler.handle(context);

    expect(transport.requests, hasLength(1));
    expect(_sentText(transport), contains('Room Kitchen, day 3'));
  });

  test('a rewrite block prompt reads the chat and app variables', () async {
    final (:container, :transport) = await _setup(
      '<rewritten text>\nnew\n</rewritten text>',
    );
    const block = BlockConfig(
      id: 'r',
      name: 'r',
      type: BlockType.rewrite,
      prompt: 'Room {{getvar::room}}, day {{getglobalvar::day}}',
    );

    final outcome = await container
        .read(extBlocksRewriteServiceProvider)
        .generateRewrite(
          block: block,
          sourceText: 'old',
          charId: _charId,
          sessionId: _sessionId,
          messageId: _messageId,
          swipeId: 0,
          messages: _messages,
          character: _character,
          persona: null,
          preset: null,
        );

    expect(outcome.text, 'new');
    expect(transport.requests, hasLength(1));
    expect(_sentText(transport), contains('Room Kitchen, day 3'));
  });

  test(
    'the ExtBlocks script API prompt reads the chat and app variables',
    () async {
      final (:container, :transport) = await _setup('<stats>\nok\n</stats>');
      await container
          .read(extensionPresetsProvider.notifier)
          .add(
            const ExtensionPreset(
              id: 'p',
              name: 'Preset',
              blocks: [
                BlockConfig(
                  id: 'stats',
                  name: 'stats',
                  prompt: 'Room {{getvar::room}}, day {{getglobalvar::day}}',
                  template: '<stats>\n\n</stats>',
                ),
              ],
            ),
          );
      await container
          .read(extensionsSettingsProvider.notifier)
          .update(const ExtensionsSettings(activePresetId: 'p'));

      final content = await container
          .read(extBlocksScriptApiProvider)
          .handle(
            ExtBlocksScriptMethods.generate,
            {
              'blocks': ['stats'],
              'messageId': 0,
            },
            {'sessionId': _sessionId, 'characterId': _charId},
          );

      expect(content, 'ok');
      expect(transport.requests, hasLength(1));
      expect(_sentText(transport), contains('Room Kitchen, day 3'));
    },
  );
}
