import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/info_blocks_repository.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/extensions/models/block_config.dart';
import 'package:glaze_flutter/features/extensions/models/extension_preset.dart';
import 'package:glaze_flutter/features/extensions/models/info_block.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_context.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/block_image_renderer.dart';
import 'package:glaze_flutter/features/extensions/services/blocks/generated_block_handler.dart';
import 'package:glaze_flutter/features/extensions/services/info_block_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_provider.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';
import 'package:glaze_flutter/features/image_gen/services/image_tag_markup.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prompt = '1girl, solo, park';
const _alice = Character(id: 'c', name: 'Alice', appearance: 'copper hair');

class _Settings extends ImageGenSettingsNotifier {
  _Settings(this.port);

  final int port;

  @override
  Future<ImageGenSettings> build() async => ImageGenSettings(
    enabled: true,
    apiType: ImageGenApiType.a1111,
    sendCharAvatar: true,
    charAppearanceSource: CharacterAppearanceSource.description,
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
  _Blocks(this.reply);

  final String reply;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #generateSingleBlockContent
      ? Future.value((content: reply, error: null))
      : super.noSuchMethod(invocation);
}

/// Whom a block's prompt was told to describe is kept with the prompt: the
/// settings of the block may have changed by the time it is drawn again.
// Apart from the widget tests: their binding answers every request with 400.
void main() {
  test('the mark follows a prompt through drawing and back', () {
    const written =
        "<img class=\"pic\" data-iig-instruction='{\"prompt\":\"a [b]\"}' "
        'src="[IMG:GEN]"> [IMG:GEN:{"prompt":"c"}]';
    Set<String> marks(String text, int index) => ImageTagMarkup.looksIn(
      ImageTagMarkup.extractImageGenInstructions(text)[index],
    );
    final marked = ImageTagMarkup.markLooks(written, ['char:c', 'persona:p']);
    expect(marks(marked, 0), {'char:c', 'persona:p'});
    expect(marks(marked, 1), {'char:c', 'persona:p'});
    expect(marked, contains('class="pic"'));

    final drawn = ImageTagMarkup.replaceTagWithResult(marked, 0, 'a.png');
    expect(marks(ImageTagMarkup.resetImageBlockAt(drawn, 0), 0), {
      'char:c',
      'persona:p',
    });
    final failed = ImageTagMarkup.replaceTagWithError(marked, 0, 'no');
    expect(marks(ImageTagMarkup.resetErrorTags(failed), 0), {
      'char:c',
      'persona:p',
    });

    // A model that copied the mark was not given anybody.
    expect(marks(ImageTagMarkup.markLooks(marked, const []), 0), isEmpty);
    expect(ImageTagMarkup.markLooks(written, const []), written);
  });

  group('a block', () {
    late HttpServer server;
    late List<String> prompts;
    late ProviderContainer container;
    late AppDatabase db;

    Future<void> start(String reply) async {
      SharedPreferences.setMockInitialValues({});
      prompts = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        prompts.add('${body['prompt']}');
        request.response
          ..headers.contentType = ContentType.json
          ..write('{"images":["iVBORw0KGgo="]}');
        await request.response.close();
      });
      db = AppDatabase.forTesting(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [
          appDbProvider.overrideWithValue(db),
          chatProvider('c').overrideWith(_Chat.new),
          apiListProvider.overrideWith(_Apis.new),
          imageGenSettingsProvider.overrideWith(() => _Settings(server.port)),
          infoBlockServiceProvider.overrideWithValue(_Blocks(reply)),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
        await server.close(force: true);
      });
      await container.read(imageGenSettingsProvider.future);
    }

    BlockContext contextOf(InfoBlock row) => BlockContext(
      charId: 'c',
      sessionId: 's',
      messageId: 'm',
      swipeId: 0,
      agentSwipeId: 0,
      messages: const [],
      blockConfig: const BlockConfig(
        id: 'b',
        name: 'b',
        prompt: "Draw: <img data-iig-instruction='{}' src=\"[IMG:GEN]\">",
      ),
      preset: const ExtensionPreset(id: 'p', name: 'p', blocks: []),
      character: _alice,
      persona: null,
      previousOutput: null,
      cancelToken: CancelToken(),
      placeholderId: row.id,
      placeholder: row,
    );

    const row = InfoBlock(
      id: 'row',
      sessionId: 's',
      messageId: 'm',
      blockId: 'b',
      blockName: 'b',
      blockType: 'generated',
      content: '',
      createdAt: 0,
    );

    test('marks what it writes, and a redraw adds nobody', () async {
      await start('[IMG:GEN:{"prompt":"$_prompt"}]');
      final done = await container
          .read(
            Provider(
              (ref) => GeneratedBlockHandler(
                ref: ref,
                repo: InfoBlocksRepository(db),
                markBlockError:
                    ({required context, required errorMessage}) async =>
                        fail(errorMessage),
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
                      force = false,
                    }) {},
              ),
            ),
          )
          .handle(contextOf(row));
      expect(done!.content, contains('looks_of'));
      expect(prompts.single, isNot(contains('copper hair')));
      await _redraw(container, db, contextOf(done));
      expect(prompts.last, isNot(contains('copper hair')));
    });

    test('a prompt from before the mark gets the appearance', () async {
      await start('');
      final old = row.copyWith(
        content:
            "<img data-iig-instruction='{\"prompt\":\"$_prompt\"}' "
            'src="a.png">',
      );
      await _redraw(container, db, contextOf(old));
      expect(prompts.single, contains('copper hair'));
    });
  });
}

Future<void> _redraw(
  ProviderContainer container,
  AppDatabase db,
  BlockContext context,
) => container
    .read(
      Provider(
        (ref) => BlockImageRenderer(
          ref: ref,
          repo: InfoBlocksRepository(db),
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
      ),
    )
    .rerun(context: context, imageToken: context.cancelToken, blockIndex: 0);
