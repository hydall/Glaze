import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/agent_definition.dart';
import '../../../../core/models/agent_run.dart';
import '../../../../core/state/agent_providers.dart';

/// Writes one run of [agent] to the run log. Never throws: the log is for
/// reading, and losing a row must not touch the turn.
///
/// [phase] overrides the agent's own phase (`AgentRun.manualPhase`); [step]
/// names a part of the agent's work that has its own request, such as Post
/// Clean's fact check. A null [agent] records nothing.
Future<void> recordAgentRun(
  Ref ref,
  AgentDefinition? agent, {
  required String sessionId,
  required String messageId,
  required bool ok,
  String? phase,
  String? step,
  String? error,
  String output = '',
  String promptJson = '[]',
  int promptTokens = 0,
  int completionTokens = 0,
  int durationMs = 0,
}) async {
  if (agent == null || !ref.mounted) return;
  try {
    await ref
        .read(agentRunRepoProvider)
        .insert(
          AgentRun(
            sessionId: sessionId,
            messageId: messageId,
            agentId: agent.id,
            agentName: step == null
                ? agent.displayName
                : '${agent.displayName} · $step',
            phase: phase ?? agent.phase,
            resultType: agent.resultType,
            ok: ok,
            error: error,
            output: output,
            promptJson: promptJson,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            durationMs: durationMs,
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  } catch (error) {
    debugPrint('[Agents] run log write failed: $error');
  }
}
