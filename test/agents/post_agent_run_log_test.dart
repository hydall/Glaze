import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/models/agent_definition.dart';
import 'package:glaze_flutter/core/models/agent_run.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/state/agent_providers.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/chat/abort_handler.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/chat/services/agents/agent_turn_service.dart';
import 'package:glaze_flutter/features/chat/services/stages/cleaner_stage.dart';
import 'package:glaze_flutter/features/chat/services/stages/ext_blocks_stage.dart';
import 'package:glaze_flutter/features/chat/services/stages/ledger_stage.dart';
import 'package:glaze_flutter/features/chat/services/stages/stage_context.dart';

/// Post agents run on engines of their own, yet the run log must name them
/// like any other agent — a run that never reached the model included.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<AgentRun>> runWith({
    AgentDefinition? rewrite,
    AgentDefinition? tracker,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [appDbProvider.overrideWithValue(db)],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    const session = ChatSession(
      id: 's',
      characterId: 'c',
      sessionIndex: 0,
      messages: [
        ChatMessage(id: 'u1', role: 'user', content: 'Hello'),
        ChatMessage(id: 'a1', role: 'assistant', content: 'Hi there'),
      ],
    );
    await container.read(chatRepoProvider).put(session);

    AsyncValue<ChatState> state = const AsyncData(ChatState(session: session));
    late AbortHandler abort;
    final stageProvider = Provider<CleanerStage>((ref) {
      abort = AbortHandler(
        ref: ref,
        charId: 'c',
        setState: (next) => state = next,
        getState: () => state,
        mutateSession: (_, _) async => null,
        loadSession: (_) async => null,
      );
      final ctx = StageContext(
        ref: ref,
        charId: 'c',
        abortHandler: abort,
        setState: (next) => state = next,
        getState: () => state,
      );
      return CleanerStage(
        ctx,
        extBlocks: ExtBlocksStage(ctx),
        ledger: LedgerStage(ctx),
      );
    });
    final stage = container.read(stageProvider);
    await stage.run(
      sessionId: 's',
      messages: session.messages,
      genId: abort.nextGenId(),
      character: const Character(id: 'c', name: 'C'),
      engineConfig: buildEngineConfig(
        rewrite: rewrite,
        tracker: tracker,
        cardRewriter: null,
        pipelineSettings: container.read(pipelineSettingsProvider),
        // No connection at all: the engine fails before any request.
        apiConfigs: const [],
        activeApiConfig: null,
      ),
    );
    return container.read(agentRunRepoProvider).forSession('s');
  }

  test('a Post Clean run is logged against the reply', () async {
    final runs = await runWith(
      rewrite: const AgentDefinition(
        id: 'clean',
        name: 'My cleaner',
        phase: AgentPhase.postProcessing,
        resultType: AgentResultType.textRewrite,
      ),
    );
    expect(runs.single.agentName, 'My cleaner');
    expect(runs.single.messageId, 'a1');
    expect(runs.single.ok, isFalse);
    expect(runs.single.error, isNotEmpty);
  });

  test('a Tracker run is logged against the reply', () async {
    final runs = await runWith(
      tracker: const AgentDefinition(
        id: 'track',
        name: 'My tracker',
        phase: AgentPhase.postProcessing,
        resultType: AgentResultType.ledgerUpdate,
      ),
    );
    expect(runs.single.agentName, 'My tracker');
    expect(runs.single.phase, AgentPhase.postProcessing);
    expect(runs.single.messageId, 'a1');
    expect(runs.single.ok, isFalse);
  });
}
