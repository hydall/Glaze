import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/chat/widgets/message_actions.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/block_modes.dart';
import 'package:glaze_flutter/features/extensions/models/extension_preset.dart';
import 'package:glaze_flutter/features/extensions/models/extensions_settings.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/providers/extension_presets_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/extensions_settings_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/info_blocks_provider.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Chat extends ChatNotifier {
  _Chat() : super('c');

  @override
  Future<ChatState> build() async => const ChatState(
    session: ChatSession(
      id: 's',
      characterId: 'c',
      sessionIndex: 0,
      messages: [ChatMessage(id: 'm', role: 'assistant', content: 'Reply')],
    ),
  );
}

const _block = BlockConfig(
  id: 'mood',
  name: 'mood',
  render: BlockRender.message,
);

/// Localization is not loaded, so labels are their keys.
const _editLabel = 'extblocks_edit_action';

void main() {
  Future<ProviderContainer> openMenu(
    WidgetTester tester, {
    BlockConfig block = _block,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        chatProvider('c').overrideWith(_Chat.new),
        characterByIdProvider('c').overrideWith((ref) => null),
        activeApiConfigProvider.overrideWithValue(null),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await tester.runAsync(() async {
      await container.read(chatProvider('c').future);
      await container
          .read(extensionPresetsProvider.notifier)
          .add(ExtensionPreset(id: 'p', name: 'p', blocks: [block]));
      await container
          .read(extensionsSettingsProvider.notifier)
          .update(const ExtensionsSettings(activePresetId: 'p'));
      await container.read(infoBlocksRepoProvider).insert(
        const InfoBlock(
          id: 'row',
          sessionId: 's',
          messageId: 'm',
          blockId: 'mood',
          blockName: 'mood',
          blockType: 'generated',
          content: 'calm',
          createdAt: 1,
        ),
      );
      await container.read(infoBlocksProvider('s').notifier).refresh();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showMessageContextMenu(
                  context: context,
                  ref: ref,
                  charId: 'c',
                  sessionId: 's',
                  content: 'Reply',
                  messageIndex: 0,
                  messageId: 'm',
                  isUser: false,
                  isTyping: false,
                  isError: false,
                  isLast: true,
                  isGenerating: false,
                  isHidden: false,
                  canDeleteSwipe: false,
                  canDeleteAgentSwipe: false,
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a block shown in the message is edited from its menu', (
    tester,
  ) async {
    final container = await openMenu(tester);
    await tester.tap(find.text(_editLabel));
    await tester.pumpAndSettle();

    expect(find.text('calm'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'angry');
    await tester.tap(find.byIcon(Icons.check));
    await tester.pumpAndSettle();

    final stored = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return container.read(infoBlocksRepoProvider).getBySessionId('s');
    });
    expect(stored!.single.content, 'angry');
    expect(container.read(infoBlocksProvider('s')).single.content, 'angry');
  });

  testWidgets('a panel block keeps its edit control in the panel only', (
    tester,
  ) async {
    await openMenu(tester, block: _block.copyWith(render: BlockRender.card));
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text(_editLabel), findsNothing);
  });
}
