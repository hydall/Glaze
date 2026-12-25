import '../../models/agent_definition.dart';
import '../../models/agent_run.dart';
import '../../models/chat_message.dart';

/// The earlier answers of [carriers] that reach the reply after [history]
/// (the whole chat up to that reply), by agent id.
///
/// * A parallel agent's answer belongs to the one reply after the turn it ran
///   beside: its anchor is followed by exactly one reply. An answer recorded
///   against the last message was written beside the reply now being replaced,
///   so a regeneration does not read it.
/// * An answer the user asked for ("run now") waits for the next reply and is
///   spent once a reply follows its anchor.
///
/// An anchor that is no longer in the chat never counts. [runs] are successful
/// runs, newest first; only an agent's newest eligible answer is taken.
Map<String, String> carriedOutputs({
  required List<AgentDefinition> carriers,
  required List<AgentRun> runs,
  required List<ChatMessage> history,
}) {
  final phases = {for (final agent in carriers) agent.id: agent.phase};
  final result = <String, String>{};
  for (final run in runs) {
    final phase = phases[run.agentId];
    if (phase == null || result.containsKey(run.agentId)) continue;
    if (!run.ok || run.output.trim().isEmpty) continue;
    final anchor = history.indexWhere((m) => m.id == run.messageId);
    if (anchor < 0) continue;
    final repliesAfter = history
        .skip(anchor + 1)
        .where((m) => m.role == 'assistant' && !m.isError && !m.isTyping)
        .length;
    final reaches = run.isManual
        ? repliesAfter == 0
        : phase == AgentPhase.parallel &&
              run.phase == AgentPhase.parallel &&
              repliesAfter == 1;
    if (reaches) result[run.agentId] = run.output;
  }
  return result;
}
