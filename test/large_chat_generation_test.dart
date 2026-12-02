import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_session_service.dart';
import 'package:glaze_flutter/features/settings/api_list_provider.dart';

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a long chat streams and saves an actual local API reply', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        await request.drain<void>();
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream')
          ..bufferOutput = false;
        for (final text in ['Local ', 'reply']) {
          response.write(
            'data: ${jsonEncode({
              'choices': [
                {
                  'index': 0,
                  'delta': {'content': text},
                  'finish_reason': null,
                },
              ],
            })}\n\n',
          );
          await response.flush();
        }
        response.write(
          'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\n'
          'data: [DONE]\n\n',
        );
        await response.close();
      });

      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [
          appDbProvider.overrideWithValue(db),
          activeApiConfigProvider.overrideWithValue(
            ApiConfig(
              id: 'loopback',
              endpoint: 'http://127.0.0.1:${server.port}/v1/chat/completions',
              model: 'test-chat',
              apiKey: 'test-key',
              stream: true,
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        ChatSessionService.clearCache();
        await db.close();
      });
      await container
          .read(characterRepoProvider)
          .put(const Character(id: 'c1', name: 'Local character'));
      final repo = container.read(chatRepoProvider);
      final history = [
        for (var i = 0; i < 60; i++)
          ChatMessage(
            id: 'm$i',
            role: i.isEven ? 'user' : 'assistant',
            content: 'Earlier message $i',
            timestamp: i + 1,
            swipes: i.isOdd ? ['Earlier message $i', 'x' * 380000] : const [],
          ),
      ];
      await repo.put(
        ChatSession(
          id: 'c1_0',
          characterId: 'c1',
          sessionIndex: 0,
          messages: history,
        ),
      );
      expect(await repo.messagesJsonLength('c1_0'), greaterThan(11000000));
      final previews = repo.watchAllSessionMetadata().listen((_) {});
      addTearDown(previews.cancel);
      await container.read(chatProvider('c1').future);
      await container
          .read(chatProvider('c1').notifier)
          .sendMessage('Reply now.');

      expect(paths, ['/v1/chat/completions']);
      final persisted = (await repo.getById('c1_0'))!;
      expect(persisted.messages.last.role, 'assistant');
      expect(persisted.messages.last.content, 'Local reply');
      expect(
        (await repo.getAllSessionMetadata()).single.lastMessageContent,
        'Local reply',
      );
    }, _LoopbackHttp());
  });
}
