import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/navigation/router.dart';
import 'package:glaze_flutter/core/services/generation_notification_service.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/providers/chat_message_jump_provider.dart';

import 'helpers/pump_glaze_app.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  Uri? matchedUri;

  setUpAll(initLocalizationOnce);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SizedBox()),
        GoRoute(
          path: '/chat/:charId',
          builder: (_, state) {
            matchedUri = state.uri;
            return const SizedBox();
          },
        ),
      ],
    );
    container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        routerProvider.overrideWithValue(router),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('notification opens its session and target message', (
    tester,
  ) async {
    await container
        .read(chatRepoProvider)
        .put(
          const ChatSession(
            id: 'notification-session',
            characterId: 'notification-character',
            sessionIndex: 7,
          ),
        );

    await pumpGlazeApp(
      tester,
      container: container,
      notificationForTesting: const NotificationNavigationData(
        charId: 'notification-character',
        sessionId: 'notification-session',
        msgId: 'notification-message',
      ),
    );
    await pumpNavigation(tester);

    final location = matchedUri;
    expect(location, isNotNull);
    expect(location!.path, '/chat/notification-character');
    expect(location.queryParameters['session'], '7');
    expect(location.queryParameters['msg'], 'notification-message');
    expect(tester.takeException(), isNull);
  });

  group('with the chat already on screen', () {
    /// Opens the character's only session, then taps a notification for
    /// [sessionId]. Returns how many pages the router stacks afterwards.
    Future<int> tapWithChatOpen(
      WidgetTester tester, {
      required String? sessionId,
    }) async {
      final chat = chatProvider('notification-character');
      await tester.runAsync(() async {
        await container
            .read(chatRepoProvider)
            .put(
              const ChatSession(
                id: 'open-session',
                characterId: 'notification-character',
                sessionIndex: 0,
              ),
            );
        container.listen(chat, (_, _) {});
        await container.read(chat.future);
      });
      expect(container.read(chat).value?.session?.id, 'open-session');

      // The tap fires on the app's first frame, before a fresh router has
      // resolved its location, so open the chat in an earlier mount.
      await pumpGlazeApp(tester, container: container);
      final router = container.read(routerProvider)
        ..go('/chat/notification-character');
      await pumpNavigation(tester);
      expect(router.state.uri.path, '/chat/notification-character');
      await tester.pumpWidget(const SizedBox());

      await pumpGlazeApp(
        tester,
        container: container,
        notificationForTesting: NotificationNavigationData(
          charId: 'notification-character',
          sessionId: sessionId,
          msgId: 'notification-message',
        ),
      );
      await pumpNavigation(tester);
      return router.routerDelegate.currentConfiguration.matches.length;
    }

    for (final sessionId in ['open-session', null]) {
      testWidgets('session $sessionId scrolls in place', (tester) async {
        expect(await tapWithChatOpen(tester, sessionId: sessionId), 1);

        final jump = container.read(
          chatMessageJumpProvider('notification-character'),
        );
        expect(jump?.sessionId, 'open-session');
        expect(jump?.messageId, 'notification-message');
      });
    }

    testWidgets('another session still opens its own page', (tester) async {
      expect(await tapWithChatOpen(tester, sessionId: 'other-session'), 2);
      expect(
        container.read(chatMessageJumpProvider('notification-character')),
        isNull,
      );
    });
  });
}
