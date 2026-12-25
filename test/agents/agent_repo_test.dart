import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/core/state/agent_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/agent_binding_repo.dart';
import 'package:glaze_flutter/core/db/repositories/agent_repo.dart';
import 'package:glaze_flutter/core/db/repositories/agent_run_repo.dart';
import 'package:glaze_flutter/core/llm/agents/agent_templates.dart';
import 'package:glaze_flutter/core/models/agent_binding.dart';
import 'package:glaze_flutter/core/models/agent_definition.dart';
import 'package:glaze_flutter/core/models/agent_run.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('deleting an agent drops its bindings', () async {
    final repo = AgentRepo(db);
    final bindings = AgentBindingRepo(db);
    await repo.put(const AgentDefinition(id: 'a', name: 'A'));
    await bindings.set(
      agentId: 'a',
      scope: AgentBindingScope.chat,
      targetId: 's',
      enabled: true,
    );
    await repo.delete('a');
    expect(await repo.getAll(), isEmpty);
    expect(await bindings.getAll(), isEmpty);
  });

  test('a null switch removes the binding', () async {
    final bindings = AgentBindingRepo(db);
    await bindings.set(
      agentId: 'a',
      scope: AgentBindingScope.character,
      targetId: 'c',
      enabled: false,
    );
    expect((await bindings.getAll()).single.enabled, isFalse);
    await bindings.set(
      agentId: 'a',
      scope: AgentBindingScope.character,
      targetId: 'c',
      enabled: null,
    );
    expect(await bindings.getAll(), isEmpty);
  });

  test('recent answers are successful context runs, newest first', () async {
    final runs = AgentRunRepo(db);
    AgentRun run(
      String message,
      String output,
      int at, {
      bool ok = true,
      String agent = 'p',
      String type = AgentResultType.contextInjection,
    }) => AgentRun(
      sessionId: 's',
      messageId: message,
      agentId: agent,
      phase: AgentPhase.parallel,
      resultType: type,
      ok: ok,
      output: output,
      promptJson: '["long"]',
      createdAt: at,
    );
    await runs.insert(run('m1', 'old', 1));
    await runs.insert(run('m2', 'newer', 2));
    await runs.insert(run('m3', 'failed', 3, ok: false));
    await runs.insert(run('m4', 'rewrite', 4, type: 'text_rewrite'));
    await runs.insert(run('m5', 'someone else', 5, agent: 'q'));

    final answers = await runs.recentAnswers('s', ['p']);
    expect(answers.map((r) => r.output), ['newer', 'old']);
    expect(answers.first.messageId, 'm2');
    expect(answers.first.promptJson, '[]');
    expect(await runs.recentAnswers('s', ['other']), isEmpty);
    expect(await runs.recentAnswers('other', ['p']), isEmpty);
  });

  test(
    'moving an agent swaps it with its neighbour of the same phase',
    () async {
      final container = ProviderContainer(
        overrides: [appDbProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      final repo = container.read(agentRepoProvider);
      AgentDefinition agent(String id, int order, String phase) =>
          AgentDefinition(id: id, name: id, order: order, phase: phase);
      await repo.put(agent('a', 0, AgentPhase.postProcessing));
      await repo.put(agent('x', 1, AgentPhase.preGeneration));
      await repo.put(agent('b', 2, AgentPhase.postProcessing));
      final notifier = container.read(agentLibraryProvider.notifier);
      Future<List<String>> ids() async => [
        for (final a in await container.read(agentLibraryProvider.future)) a.id,
      ];

      await notifier.move('b', up: true);
      expect(await ids(), ['b', 'x', 'a']);
      await notifier.move('b', up: true);
      expect(await ids(), ['b', 'x', 'a']);
      await notifier.move('b', up: false);
      expect(await ids(), ['a', 'x', 'b']);
    },
  );

  test('the run log keeps a bounded number of rows per chat', () async {
    final runs = AgentRunRepo(db);
    for (var i = 0; i < AgentRunRepo.keepPerSession + 5; i++) {
      await runs.insert(
        AgentRun(
          sessionId: 's',
          agentId: 'a',
          phase: AgentPhase.preGeneration,
          resultType: AgentResultType.contextInjection,
          createdAt: i,
        ),
      );
    }
    final kept = await runs.forSession('s', limit: 1000);
    expect(kept, hasLength(AgentRunRepo.keepPerSession));
    expect(kept.first.createdAt, AgentRunRepo.keepPerSession + 4);
  });

  test('every template builds a valid, unnamed agent shape', () {
    for (final template in agentTemplates) {
      final agent = template.build();
      expect(
        AgentResultType.allowedFor(agent.phase),
        contains(agent.resultType),
        reason: template.id,
      );
    }
  });
}
