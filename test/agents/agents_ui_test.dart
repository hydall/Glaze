import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/agent_definition.dart';
import 'package:glaze_flutter/core/models/agent_run.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/navigation/router.dart';
import 'package:glaze_flutter/core/state/agent_providers.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/agents/chat_agents_sheet.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';

import '../helpers/pump_glaze_app.dart';

const _session = ChatSession(
  id: 's',
  characterId: 'c',
  sessionIndex: 0,
  messages: [
    ChatMessage(id: 'u1', role: 'user', content: 'Hello'),
    ChatMessage(id: 'a1', role: 'assistant', content: 'Hi'),
  ],
);

class _StubChat extends ChatNotifier {
  _StubChat(super.arg);

  @override
  Future<ChatState> build() async => const ChatState(session: _session);
}

AgentDefinition _post(String id, int order) => AgentDefinition(
  id: id,
  name: id,
  order: order,
  phase: AgentPhase.postProcessing,
  resultType: AgentResultType.textRewrite,
  enabledGlobally: true,
);

void main() {
  setUpAll(initLocalizationOnce);

  Future<ProviderContainer> open(WidgetTester tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        appDbProvider.overrideWithValue(db),
        chatProvider('c').overrideWith(() => _StubChat('c')),
        routerProvider.overrideWithValue(
          buildRouter(GlobalKey<NavigatorState>(), isForceMobile: () => true),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final agents = container.read(agentRepoProvider);
    await agents.put(_post('Clean one', 0));
    await agents.put(_post('Clean two', 1));
    await container
        .read(agentRunRepoProvider)
        .insert(
          const AgentRun(
            sessionId: 's',
            messageId: 'a1',
            agentId: 'Clean one',
            agentName: 'Clean one',
            phase: AgentPhase.postProcessing,
            resultType: AgentResultType.textRewrite,
            ok: true,
            output: 'Cleaner text',
            durationMs: 2500,
            createdAt: 1,
          ),
        );
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpGlazeApp(
      tester,
      container: container,
      prefsSeed: const {
        'guide_tabs_shown': true,
        'guide_tools_shown': true,
        'guide_chat_shown': true,
      },
    );
    return container;
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('the library moves an agent and edits its rewrite rules', (
    tester,
  ) async {
    final container = await open(tester);
    container.read(routerProvider).go('/tools/agents');
    await pumpNavigation(tester);
    await pumpNavigation(tester);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Clean one'), lessThan(top('Clean two')));

    await tester.tap(find.byIcon(Icons.more_vert).last);
    await pumpNavigation(tester);
    expect(find.text('Move down'), findsNothing);
    await tester.tap(find.text('Move up'));
    await pumpNavigation(tester);
    await pumpNavigation(tester);
    expect(top('Clean two'), lessThan(top('Clean one')));

    await tester.tap(find.text('Clean two'));
    await pumpNavigation(tester);
    await tester.scrollUntilVisible(
      find.text('Banned words'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Rewrite rules'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('the chat sheet shows the cost, the clash and the last turn', (
    tester,
  ) async {
    await open(tester);
    showChatAgentsSheet(tester.element(find.byType(Navigator).last), 'c');
    await pumpNavigation(tester);
    await pumpNavigation(tester);

    expect(find.textContaining('+2 requests per reply'), findsOneWidget);
    expect(
      find.textContaining('Does not run: «Clean one» already does this'),
      findsOneWidget,
    );
    expect(find.text('Around the last reply'), findsOneWidget);
    expect(find.text('2.5 s'), findsOneWidget);

    await tester.tap(find.text('Clean two'));
    await pumpNavigation(tester);
    expect(find.text('Run now'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });
}
