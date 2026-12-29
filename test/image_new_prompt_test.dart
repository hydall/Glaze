import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/persona_resolution.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/block_modes.dart';
import 'package:glaze_flutter/features/extensions/models/block_run_status.dart';
import 'package:glaze_flutter/features/extensions/models/extension_preset.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/providers/extension_presets_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/extensions_settings_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/info_blocks_provider.dart';
import 'package:glaze_flutter/features/extensions/services/extension_post_gen_service.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _message = ChatMessage(
  id: 'm',
  role: 'assistant',
  content: 'Hi <img data-iig-instruction=\'{"prompt":"own"}\' src="a.png">',
);

class _Chat extends ChatNotifier {
  _Chat() : super('c');

  @override
  Future<ChatState> build() async => const ChatState(
    session: ChatSession(
      id: 's',
      characterId: 'c',
      sessionIndex: 0,
      messages: [_message],
    ),
  );
}

class _PostGen implements ExtensionPostGenService {
  final runs = <String>[];

  @override
  Future<void> rerunBlock({
    required String blockId,
    required String messageId,
    required int swipeId,
    required int agentSwipeId,
    required String sessionId,
    required String charId,
    required List<ChatMessage> messages,
    required Character character,
    required Persona? persona,
  }) async => runs.add('$sessionId/$messageId/$blockId with ${persona?.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A block's model that fails with [error], or is stopped while it writes.
class _Blocks implements InfoBlockService {
  _Blocks({this.error});

  final String? error;
  late void Function() stop;
  int runs = 0;

  Future<({String? content, String? error})> _run() async {
    runs++;
    if (error == null) stop();
    return (content: null, error: error);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #generateSingleBlockContent
      ? _run()
      : super.noSuchMethod(invocation);
}

/// A picture of a block shown in the message has no panel row to run the block
/// from, so its own menu does it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A message with a picture of its own and one from each of two blocks.
  Future<ProviderContainer> open(List<Override> overrides) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        chatProvider('c').overrideWith(_Chat.new),
        characterByIdProvider(
          'c',
        ).overrideWithValue(const Character(id: 'c', name: 'Alice')),
        effectivePersonaForChatProvider((
          charId: 'c',
          sessionId: 's',
        )).overrideWithValue(const Persona(id: 'p', name: 'Bob')),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await container.read(chatProvider('c').future);
    container
      ..read(extensionsSettingsProvider)
      ..read(extensionPresetsProvider)
      ..read(infoBlocksProvider('s'));
    // Both start by loading what is stored: nothing.
    await pumpEventQueue();
    const written = BlockConfig(
      id: 'comic',
      name: 'comic',
      prompt: 'Draw it.',
      render: BlockRender.message,
    );
    await container
        .read(extensionPresetsProvider.notifier)
        .add(
          ExtensionPreset(
            id: 'p',
            name: 'p',
            blocks: [
              written,
              written.copyWith(
                id: 'fixed',
                name: 'fixed',
                source: BlockSource.carried,
                order: 1,
              ),
            ],
          ),
        );
    await container.read(extensionsSettingsProvider.notifier).selectPreset('p');
    for (final id in ['comic', 'fixed']) {
      container
          .read(infoBlocksProvider('s').notifier)
          .addOrReplace(
            InfoBlock(
              id: 'row-$id',
              sessionId: 's',
              messageId: 'm',
              blockId: id,
              blockName: id,
              blockType: 'generated',
              content:
                  '<img data-iig-instruction=\'{"prompt":"$id"}\' src="b.png">',
              createdAt: 0,
              status: BlockRunStatus.done,
            ),
          );
    }
    return container;
  }

  test('only a picture written by a block can get a new prompt', () async {
    final postGen = _PostGen();
    final container = await open([
      extensionPostGenServiceProvider.overrideWithValue(postGen),
    ]);

    final chat = container.read(chatProvider('c').notifier);
    expect(
      [for (var i = 0; i < 4; i++) chat.canRewriteImagePrompt('m', i)],
      [false, true, false, false],
    );
    expect(chat.canRewriteImagePrompt('gone', 1), isFalse);

    await chat.rerunBlockOfImage('m', 0);
    expect(postGen.runs, isEmpty);
    await chat.rerunBlockOfImage('m', 1);
    expect(postGen.runs, ['s/m/comic with Bob']);
  });

  group('the pictures a block had come back', () {
    Future<void> rerun(_Blocks blocks) async {
      final container = await open([
        infoBlockServiceProvider.overrideWithValue(blocks),
      ]);
      final repo = container.read(infoBlocksRepoProvider);
      final row = container
          .read(infoBlocksProvider('s'))
          .firstWhere((row) => row.blockId == 'comic');
      await repo.insert(row);
      blocks.stop = container
          .read(extensionPostGenServiceProvider)
          .cancelBlocks;

      // Twice: the second run must not take the failure for a result.
      for (var i = 0; i < 2; i++) {
        await container
            .read(chatProvider('c').notifier)
            .rerunBlockOfImage('m', 1);
        final stored = (await repo.getByMessageId('s', 'm')).single;
        final shown = container
            .read(infoBlocksProvider('s'))
            .firstWhere((row) => row.blockId == 'comic');
        for (final it in [stored, shown]) {
          expect(it.content, row.content);
          expect(it.status, BlockRunStatus.done);
        }
      }
      expect(blocks.runs, 2);
    }

    test('when its model fails', () => rerun(_Blocks(error: '429 rate limit')));
    test('when it is stopped', () => rerun(_Blocks()));
  });
}
