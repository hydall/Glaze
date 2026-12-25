import '../../core/models/agent_run.dart';
import '../../core/models/chat_message.dart';

/// What the agents did around the chat's last reply: the newest run of each
/// agent (and of each step of it) recorded against that reply or against the
/// message it answers, oldest first. [runs] are newest first.
///
/// A swipe runs every agent again, so older runs on the same messages are the
/// ones of the replaced replies.
List<AgentRun> runsOfLastTurn(List<AgentRun> runs, List<ChatMessage> messages) {
  final reply = messages.lastIndexWhere(
    (m) => m.role == 'assistant' && !m.isError && !m.isTyping,
  );
  if (reply < 0) return const [];
  final anchors = {messages[reply].id, if (reply > 0) messages[reply - 1].id};
  final newest = <String, AgentRun>{};
  for (final run in runs) {
    if (run.isManual || !anchors.contains(run.messageId)) continue;
    newest.putIfAbsent('${run.agentId}|${run.agentName}', () => run);
  }
  return newest.values.toList().reversed.toList();
}
