// A pending image block must end in an outcome: drawn, or a card that says why
// it was not. One left pending reads "Image queued…" with nothing running.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_session_service.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_context.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_image_renderer.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_tag_markup.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pending = '[IMG:GEN:{"prompt":"one"}] [IMG:GEN:{"prompt":"two"}]';

class _BrokenSettings extends ImageGenSettingsNotifier {
  @override
  Future<ImageGenSettings> build() => throw StateError('broken settings');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer containerWith({bool brokenSettings = false}) {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDbProvider.overrideWithValue(db),
        imageStorageProvider.overrideWith(
          (_) async => ImageStorageService(Directory.systemTemp.path),
        ),
        if (brokenSettings)
          imageGenSettingsProvider.overrideWith(_BrokenSettings.new),
      ],
    );
    addTearDown(() async {
      container.dispose();
      ChatSessionService.clearCache();
      await db.close();
    });
    return container;
  }

  Future<String> renderBlock(ProviderContainer container) {
    const row = InfoBlock(
      id: 'row',
      sessionId: 's',
      messageId: 'm',
      blockId: 'b',
      blockName: 'Block',
      blockType: 'generated',
      content: '',
      createdAt: 0,
    );
    final renderer = Provider(
      (ref) => BlockImageRenderer(
        ref: ref,
        repo: ref.read(infoBlocksRepoProvider),
        publishStreamingBlockContent:
            ({
              required charId,
              required sessionId,
              required messageId,
              required placeholder,
              required content,
              force = false,
            }) {},
      ),
    );
    return container
        .read(renderer)
        .render(
          sourceContent: _pending,
          context: BlockContext(
            charId: 'c',
            sessionId: 's',
            messageId: 'm',
            swipeId: 0,
            messages: const [],
            blockConfig: const BlockConfig(id: 'b', name: 'Block'),
            preset: null,
            character: const Character(id: 'c', name: 'Test'),
            persona: null,
            previousOutput: null,
            cancelToken: CancelToken(),
            placeholderId: 'row',
            placeholder: row,
          ),
        );
  }

  List<ImageBlockKind> kindsOf(String text) =>
      ImageTagMarkup.scanImageBlocks(text).map((b) => b.kind).toList();

  test(
    'an ext block waits for image settings that are not loaded yet',
    () async {
      final container = containerWith();
      expect(container.exists(imageGenSettingsProvider), isFalse);

      final drawn = await renderBlock(container);

      // Switched off by default, which is an outcome; skipping was not.
      expect(drawn, contains('Image generation disabled'));
      expect(kindsOf(drawn), [ImageBlockKind.error, ImageBlockKind.error]);
    },
  );

  test(
    'an ext block whose setup fails turns every picture into a card',
    () async {
      final drawn = await renderBlock(containerWith(brokenSettings: true));
      expect(drawn, contains('broken settings'));
      expect(kindsOf(drawn), [ImageBlockKind.error, ImageBlockKind.error]);
    },
  );

  group('a message with blocks left pending', () {
    Future<String> retryFirst(ProviderContainer container) async {
      const session = ChatSession(
        id: 'c_0',
        characterId: 'c',
        sessionIndex: 0,
        messages: [
          ChatMessage(
            id: 'm',
            role: 'assistant',
            content: _pending,
            swipes: [_pending],
          ),
        ],
      );
      await container
          .read(characterRepoProvider)
          .put(const Character(id: 'c', name: 'Test', currentSessionIndex: 0));
      await container.read(chatRepoProvider).put(session);
      await container.read(chatProvider('c').future);
      // Opening the chat turns leftovers into error cards; put the message
      // back the way a run that never started leaves it in an open chat.
      await container.read(chatRepoProvider).put(session);
      final notifier = container.read(chatProvider('c').notifier);
      notifier.state = const AsyncData(ChatState(session: session));

      await notifier.retryImageGenerationForMessage(
        'm',
        failedOnly: true,
        blockIndex: 0,
      );

      expect(
        container.read(chatProvider('c')).requireValue.isGeneratingImage,
        isFalse,
      );
      final stored = await container.read(chatRepoProvider).getById('c_0');
      return stored!.messages.single.content;
    }

    test('can be generated from the block itself', () async {
      final content = await retryFirst(containerWith());
      expect(content, contains('Image generation disabled'));
      expect(kindsOf(content), isNot(contains(ImageBlockKind.pending)));
    });

    test('shows why when the run cannot be set up', () async {
      final content = await retryFirst(containerWith(brokenSettings: true));
      expect(content, contains('broken settings'));
      expect(kindsOf(content), isNot(contains(ImageBlockKind.pending)));
    });
  });
}
