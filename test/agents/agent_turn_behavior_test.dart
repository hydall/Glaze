import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/llm/agents/agent_batch.dart';
import 'package:glaze_flutter/core/llm/agents/agent_call_runner.dart';
import 'package:glaze_flutter/core/llm/agents/agent_carry_over.dart';
import 'package:glaze_flutter/core/llm/agents/agent_cost.dart';
import 'package:glaze_flutter/core/llm/agents/agent_engine_settings.dart';
import 'package:glaze_flutter/core/llm/agents/agent_turn_plan.dart';
import 'package:glaze_flutter/core/llm/aux_llm_client.dart';
import 'package:glaze_flutter/core/llm/generation_context_inputs.dart';
import 'package:glaze_flutter/core/llm/generation_phase.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';
import 'package:glaze_flutter/core/models/agent_definition.dart';
import 'package:glaze_flutter/core/models/agent_run.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/pipeline_settings.dart';
import 'package:glaze_flutter/core/state/agent_providers.dart';
import 'package:glaze_flutter/core/state/db_provider.dart';
import 'package:glaze_flutter/features/agents/agent_labels.dart';
import 'package:glaze_flutter/features/agents/agent_last_turn.dart';
import 'package:glaze_flutter/features/chat/services/agents/agent_turn_service.dart';
import 'package:glaze_flutter/features/chat/state/generation_phase_provider.dart';

AgentDefinition agent(
  String id, {
  String phase = AgentPhase.preGeneration,
  String? resultType,
  int everyN = 1,
  Map<String, dynamic> settings = const {},
  bool runAlone = false,
}) => AgentDefinition(
  id: id,
  name: id,
  phase: phase,
  resultType: resultType ?? AgentResultType.allowedFor(phase).first,
  cadence: AgentCadence(everyN: everyN),
  settings: settings,
  runAlone: runAlone,
);

ChatMessage user(String id) => ChatMessage(id: id, role: 'user', content: id);
ChatMessage reply(String id) =>
    ChatMessage(id: id, role: 'assistant', content: id);

AgentRun run(
  String agentId,
  String messageId,
  String output, {
  String phase = AgentPhase.parallel,
  int at = 0,
  bool ok = true,
}) => AgentRun(
  sessionId: 's',
  messageId: messageId,
  agentId: agentId,
  agentName: agentId,
  phase: phase,
  resultType: AgentResultType.contextInjection,
  ok: ok,
  output: output,
  createdAt: at,
);

/// Answers every request with the agent's id and notes who was running.
class _FakeRunner extends AgentCallRunner {
  final void Function() onCall;
  final List<String> calls = [];

  _FakeRunner(this.onCall);

  @override
  Future<AgentCallResult> run({
    required AgentDefinition agent,
    required List<Map<String, String>> messages,
    required AuxApiConfig config,
    required double fallbackTemperature,
    CancelToken? cancelToken,
    String? sessionId,
    String? messageId,
  }) async {
    calls.add(agent.id);
    onCall();
    return AgentCallResult(agent: agent, ok: true, output: 'from ${agent.id}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('carried answers', () {
    final parallel = agent('p', phase: AgentPhase.parallel, everyN: 3);
    final pre = agent('n', everyN: 5);
    Map<String, String> carried(
      List<AgentRun> runs,
      List<ChatMessage> history,
    ) =>
        carriedOutputs(carriers: [parallel, pre], runs: runs, history: history);

    test('a parallel answer reaches the one reply after its turn', () {
      final runs = [run('p', 'u1', 'idea')];
      expect(carried(runs, [user('u1'), reply('a1'), user('u2')]), {
        'p': 'idea',
      });
      expect(
        carried(runs, [
          user('u1'),
          reply('a1'),
          user('u2'),
          reply('a2'),
          user('u3'),
        ]),
        isEmpty,
      );
    });

    test('a regeneration does not read the answer written beside it', () {
      expect(carried([run('p', 'u1', 'idea')], [user('u1')]), isEmpty);
    });

    test('an answer to a deleted message is dropped, an older one is not', () {
      expect(
        carried(
          [run('p', 'gone', 'stale'), run('p', 'u1', 'idea')],
          [user('u1'), reply('a1'), user('u2')],
        ),
        {'p': 'idea'},
      );
    });

    test('an answer by hand waits for the next reply and is spent by it', () {
      final runs = [run('n', 'a1', 'note', phase: AgentRun.manualPhase)];
      expect(carried(runs, [user('u1'), reply('a1'), user('u2')]), {
        'n': 'note',
      });
      expect(carried(runs, [user('u1'), reply('a1')]), {'n': 'note'});
      expect(
        carried(runs, [user('u1'), reply('a1'), user('u2'), reply('a2')]),
        isEmpty,
      );
      // Regenerating a1: the note was written after it.
      expect(carried(runs, [user('u1')]), isEmpty);
    });

    test('an automatic pre-generation answer is never reused', () {
      expect(
        carried(
          [run('n', 'u1', 'old', phase: AgentPhase.preGeneration)],
          [user('u1'), reply('a1'), user('u2')],
        ),
        isEmpty,
      );
    });

    test('the plan carries parallel agents that are not due', () {
      final plan = AgentTurnPlan.build(
        enabled: [parallel, pre, agent('always')],
        history: [user('u1')],
      );
      expect(plan.parallel, isEmpty);
      expect(plan.carriers.map((a) => a.id), ['p', 'n']);
      expect(plan.touchesPrompt, isTrue);
    });
  });

  test('a turn carries, runs and records its context agents', () async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    late ProviderContainer container;
    final seen = <List<String>>[];
    final runner = _FakeRunner(
      () => seen.add([
        for (final a in container.read(runningAgentsProvider('c'))) a.name,
      ]),
    );
    final serviceProvider = Provider(
      (ref) => AgentTurnService(ref, runner: runner),
    );
    container = ProviderContainer(
      overrides: [appDbProvider.overrideWithValue(db)],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);

    final runs = container.read(agentRunRepoProvider);
    await runs.insert(run('p', 'u1', 'idea'));
    final history = [user('u1'), reply('a1'), user('u2')];
    final plan = AgentTurnPlan.build(
      enabled: [
        agent('p', phase: AgentPhase.parallel, everyN: 3),
        agent('n', runAlone: true),
      ],
      history: history,
    );
    final additions = await container
        .read(serviceProvider)
        .runBeforeReply(
          plan: plan,
          inputs: GenerationContextInputs(
            character: const Character(id: 'c', name: 'C'),
            history: history,
            sessionId: 's',
            apiConfig: const ApiConfig(
              id: 'chat',
              name: 'chat',
              endpoint: 'https://x/v1',
              apiKey: 'k',
              model: 'm',
            ),
          ),
          history: history,
          sessionId: 's',
          anchorMessageId: 'u2',
          cancelToken: CancelToken(),
          isAborted: () => false,
        );

    expect(runner.calls, ['n']);
    expect(seen, [
      ['n'],
    ]);
    expect(container.read(runningAgentsProvider('c')), isEmpty);
    expect(additions.outputs, {'p': 'idea', 'n': 'from n'});
    expect(additions.blocks, isNotEmpty);
    final log = await runs.forSession('s');
    expect(log.first.agentId, 'n');
    expect(log.first.messageId, 'u2');
  });

  test('agents on different keys or parameters never share a request', () {
    AuxApiConfig config({String key = 'k'}) => AuxApiConfig(
      endpoint: 'https://x/v1',
      apiKey: key,
      model: 'm',
      protocol: 'openai',
    );
    expect(batchConnectionKey(config()), batchConnectionKey(config()));
    expect(
      batchConnectionKey(config()),
      isNot(batchConnectionKey(config(key: 'other'))),
    );
  });

  group('cost', () {
    test('agents sharing a request are counted once', () {
      expect(agentTurnCost([agent('a'), agent('b')]).requests, 1);
      expect(
        agentTurnCost([agent('a'), agent('b', runAlone: true)]).requests,
        2,
      );
    });

    test('cadence lowers it and Post Clean asks twice', () {
      expect(agentTurnCost([agent('a', everyN: 4)]).requests, 0.25);
      final cost = agentTurnCost([
        agent('c', phase: AgentPhase.postProcessing),
      ]);
      expect(cost.requests, 2);
      expect(cost.blocking, 0);
    });
  });

  test('the reply reaches a post prompt as it is, macros in it included', () {
    final context = MacroContext(
      charName: 'Ann',
      charId: 'c',
      sessionId: 's',
      extBlocks: agentMacroValues({'x': 'notes'}, response: 'Hi {{char}}'),
    );
    expect(
      replaceMacros('{{agent::x}} / {{response}}', context).text,
      'notes / Hi {{char}}',
    );
    expect(
      replaceMacros(
        '{{response}}',
        const MacroContext(charName: 'Ann', charId: 'c', sessionId: 's'),
      ).text,
      '{{response}}',
    );
  });

  test('rewrite settings of the agent reach the engine', () {
    final config = buildEngineConfig(
      rewrite: agent(
        'c',
        phase: AgentPhase.postProcessing,
        settings: const {
          RewriteAgentSettings.bannedWordsKey: 'ozone',
          RewriteAgentSettings.historyMessagesKey: 4,
        },
      ),
      tracker: null,
      cardRewriter: null,
      pipelineSettings: const PipelineSettings(),
      apiConfigs: const [],
      activeApiConfig: null,
      agentOutputs: const {'x': 'notes'},
    );
    final cleaner = config.pipelineSettings.cleaner;
    expect(cleaner.postCleanerBannedWords, 'ozone');
    expect(cleaner.postCleanerHistoryMessages, 4);
    expect(config.rewriteAgent?.id, 'c');
    expect(config.agentOutputs, {'x': 'notes'});
  });

  test('a second post agent of one kind says it does not run', () {
    final first = agent('c1', phase: AgentPhase.postProcessing);
    final second = agent('c2', phase: AgentPhase.postProcessing);
    final card = agent(
      'card',
      phase: AgentPhase.postProcessing,
      resultType: AgentResultType.cardUpdateProposal,
    );
    final active = [first, second, card];
    expect(agentIdleReason(first, active), isNull);
    expect(agentIdleReason(second, active), 'agents_idle_duplicate');
    expect(agentIdleReason(card, active), 'agents_idle_needs_tracker');
  });

  test('the last turn shows the newest run of each agent', () {
    final messages = [user('u1'), reply('a1'), user('u2'), reply('a2')];
    final shown = runsOfLastTurn([
      run('clean', 'a2', 'new', phase: AgentPhase.postProcessing, at: 5),
      run('note', 'u2', 'second swipe', phase: AgentPhase.preGeneration, at: 4),
      run('note', 'u2', 'first swipe', phase: AgentPhase.preGeneration, at: 3),
      run('note', 'u1', 'earlier turn', phase: AgentPhase.preGeneration, at: 1),
    ], messages);
    expect(shown.map((r) => r.output), ['second swipe', 'new']);
  });

  test('the phase label names agents only while the reply waits for them', () {
    const running = [
      RunningAgent(id: 'a', name: 'A', phase: AgentPhase.preGeneration),
    ];
    expect(
      generationPhaseLabel(GenerationPhase.agents, agents: running),
      'gen_phase_agents_named',
    );
    expect(
      generationPhaseLabel(GenerationPhase.streaming, agents: running),
      'gen_phase_streaming',
    );
    expect(generationPhaseLabel(GenerationPhase.agents), 'gen_phase_agents');
  });
}
