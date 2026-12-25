import '../../models/agent_definition.dart';
import '../tokenizer.dart';
import 'agent_batch.dart';
import 'agent_turn_plan.dart';

/// What a chat's agents add to one reply on average.
class AgentTurnCost {
  /// Requests, after agents on one connection are merged into one.
  final double requests;

  /// Tokens of the agents' own instructions, without the chat they read.
  final int instructionTokens;

  /// Agents the reply waits for.
  final int blocking;

  const AgentTurnCost({
    this.requests = 0,
    this.instructionTokens = 0,
    this.blocking = 0,
  });
}

/// Replies the cost is averaged over — enough for any mix of the everyday
/// "every 2nd / 3rd / 5th reply" cadences to repeat.
const _sampleReplies = 60;

/// A Tracker reviews its state once in this many replies (see
/// `LedgerReconciliationPlanner.acceptedChunksPerRun`).
const _reconcileEvery = 5;

/// Averages [enabled] agents over their every-N cadence. Keywords are ignored
/// (they can only lower it), and so are retries.
AgentTurnCost agentTurnCost(List<AgentDefinition> enabled) {
  var requests = 0.0;
  var tokens = 0.0;
  final blockTokens = {
    for (final agent in enabled) agent.id: _instructionTokens(agent),
  };
  final unconditional = [
    for (final agent in enabled)
      agent.copyWith(cadence: agent.cadence.copyWith(keywords: const [])),
  ];
  String connection(AgentDefinition agent) => [
    agent.connection.mode,
    agent.connection.apiConfigId,
    agent.connection.model,
  ].join('|');

  for (var reply = 1; reply <= _sampleReplies; reply++) {
    final plan = AgentTurnPlan.forReply(
      enabled: unconditional,
      history: const [],
      turnNumber: reply,
    );
    for (final group in [...plan.preGenerationWaves, plan.parallel]) {
      requests += groupForBatching(group, connection).length;
      for (final agent in group) {
        tokens += blockTokens[agent.id]!;
      }
    }
    final rewrite = plan.firstOfType(AgentResultType.textRewrite);
    if (rewrite != null) {
      // The fact check, then the rewrite.
      requests += 2;
      tokens += blockTokens[rewrite.id]!;
    }
    final tracker = plan.firstOfType(AgentResultType.ledgerUpdate);
    if (tracker != null) {
      requests += 1 + 1 / _reconcileEvery;
      tokens += blockTokens[tracker.id]!;
      if (plan.firstOfType(AgentResultType.cardUpdateProposal) != null) {
        requests += 1 / _reconcileEvery;
      }
    }
  }
  return AgentTurnCost(
    requests: requests / _sampleReplies,
    instructionTokens: (tokens / _sampleReplies).round(),
    blocking: enabled
        .where((agent) => agent.phase == AgentPhase.preGeneration)
        .length,
  );
}

int _instructionTokens(AgentDefinition agent) => estimateTokens(
  [
    for (final block in agent.activeBlocks)
      if (block.enabled) block.content,
  ].join('\n'),
);
