import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/block_run_status.dart';
import 'package:glaze_flutter/features/extensions/models/extension_preset.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/providers/extension_presets_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/extensions_settings_provider.dart';
import 'package:glaze_flutter/features/extensions/providers/info_blocks_provider.dart';
import 'package:glaze_flutter/features/extensions/services/extension_post_gen_service.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_tag_markup.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _character = Character(id: 'c', name: 'Alice');

class _Settings extends ImageGenSettingsNotifier {
  _Settings(this.port);

  final int port;

  @override
  Future<ImageGenSettings> build() async => ImageGenSettings(
    enabled: true,
    apiType: ImageGenApiType.a1111,
    a1111: A1111ImageSettings(endpoint: 'http://127.0.0.1:$port'),
  );

  @override
  Future<ImageGenService> getServiceAsync() async =>
      ImageGenService(ImageStorageService(Directory.systemTemp.path));
}

class _Chat extends ChatNotifier {
  _Chat() : super('c');

  @override
  Future<ChatState> build() async => const ChatState();
}

class _Apis extends ApiListNotifier {
  @override
  Future<List<ApiConfig>> build() async => const [];
}

class _Blocks implements InfoBlockService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #generateSingleBlockContent
      ? Future.value((
          content: '<p>text</p>[IMG:GEN:{"prompt":"new"}]',
          error: null,
        ))
      : super.noSuchMethod(invocation);
}

// Apart from the widget tests: their binding answers every request with 400.
void main() {
  late ProviderContainer container;

  /// Completes on each request to an image server that never answers.
  late StreamIterator<HttpRequest> requests;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = StreamIterator(server);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        chatProvider('c').overrideWith(_Chat.new),
        apiListProvider.overrideWith(_Apis.new),
        imageGenSettingsProvider.overrideWith(() => _Settings(server.port)),
        infoBlockServiceProvider.overrideWithValue(_Blocks()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
      await server.close(force: true);
    });
    await container.read(imageGenSettingsProvider.future);
    container
      ..read(extensionsSettingsProvider)
      ..read(extensionPresetsProvider)
      ..read(infoBlocksProvider('s'));
    await pumpEventQueue();
    await container
        .read(extensionPresetsProvider.notifier)
        .add(
          const ExtensionPreset(
            id: 'p',
            name: 'p',
            blocks: [BlockConfig(id: 'b', name: 'b', prompt: 'Draw it.')],
          ),
        );
    await container.read(extensionsSettingsProvider.notifier).selectPreset('p');
  });

  ExtensionPostGenService service() =>
      container.read(extensionPostGenServiceProvider);

  Future<void> storeRow(String content) async {
    final row = InfoBlock(
      id: 'row',
      sessionId: 's',
      messageId: 'm',
      blockId: 'b',
      blockName: 'b',
      blockType: 'generated',
      content: content,
      createdAt: 0,
      status: BlockRunStatus.done,
    );
    await container.read(infoBlocksRepoProvider).insert(row);
    container.read(infoBlocksProvider('s').notifier).addOrReplace(row);
  }

  Future<void> runBlock() => service().rerunBlock(
    blockId: 'b',
    messageId: 'm',
    swipeId: 0,
    agentSwipeId: -1,
    sessionId: 's',
    charId: 'c',
    messages: const [],
    character: _character,
    persona: null,
  );

  Future<void> redraw([int? imageIndex]) => service().rerunImageOnly(
    blockId: 'b',
    messageId: 'm',
    swipeId: 0,
    agentSwipeId: -1,
    sessionId: 's',
    charId: 'c',
    character: _character,
    persona: null,
    imageIndex: imageIndex,
  );

  void cancelPicture() =>
      service().cancelBlockImages(messageId: 'm', blockId: 'b');

  InfoBlock shown() => container.read(infoBlocksProvider('s')).single;

  /// Waits for the image request, then runs [cancel] and the rest of [run].
  Future<void> cancelWhileDrawing(
    Future<void> run,
    void Function() cancel,
  ) async {
    expect(await requests.moveNext(), isTrue);
    expect(shown().status, BlockRunStatus.running);
    cancel();
    await run.timeout(const Duration(seconds: 5));
  }

  Future<void> expectBoth(BlockRunStatus status, Matcher content) async {
    final stored = await container
        .read(infoBlocksRepoProvider)
        .getByMessageId('s', 'm');
    for (final row in [stored.single, shown()]) {
      expect(row.status, status);
      expect(row.content, content);
    }
  }

  const two =
      '<p>old</p><img data-iig-instruction=\'{"prompt":"cat"}\' '
      "data-iig-variants='a.png;;b.png' data-iig-index='0' src=\"a.png\">";

  for (final (name, cancel) in [
    ('Stop', () => service().cancelBlocks()),
    ('the picture button', cancelPicture),
  ]) {
    test('$name ends a redraw and brings the old picture back', () async {
      await storeRow(two);
      await cancelWhileDrawing(redraw(), cancel);
      await expectBoth(BlockRunStatus.done, contains('<p>old</p>'));
      final block = ImageTagMarkup.scanImageBlocks(shown().content).single;
      expect(block.kind, ImageBlockKind.result);
      expect(block.imagePath, 'a.png');
      expect(block.paths, ['a.png', 'b.png']);
    });
  }

  test('a redraw waiting in the queue is cancelled with the first', () async {
    await storeRow('$two$two');
    final first = redraw(0);
    final second = redraw(1);
    await cancelWhileDrawing(first, () => service().cancelBlocks());
    // The image server never answers: one that went on would hang here.
    await second.timeout(const Duration(seconds: 5));
    await expectBoth(BlockRunStatus.done, isNot(contains('IMG:GEN')));
  });

  test('cancelling the picture keeps the text of a new block', () async {
    await cancelWhileDrawing(runBlock(), cancelPicture);
    await expectBoth(
      BlockRunStatus.done,
      allOf(startsWith('<p>text</p>[IMG:ERROR:'), contains('new')),
    );
    expect(
      ImageTagMarkup.hasImageGenTags(
        ImageTagMarkup.resetErrorTags(shown().content),
      ),
      isTrue,
    );
  });

  test('Stop keeps the text that was already written', () async {
    await cancelWhileDrawing(runBlock(), () => service().cancelBlocks());
    await expectBoth(
      BlockRunStatus.stopped,
      startsWith('<p>text</p>[IMG:ERROR:'),
    );
  });
}
