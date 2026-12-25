import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/agents/agent_cost.dart';
import '../../core/models/agent_binding.dart';
import '../../core/models/agent_definition.dart';
import '../../core/models/agent_run.dart';
import '../../core/state/agent_providers.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_switch.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../../shared/widgets/menu_group.dart';
import '../chat/chat_provider.dart';
import '../chat/services/agents/agent_turn_service.dart';
import 'agent_labels.dart';
import 'agent_last_turn.dart';
import 'agent_run_log_sheet.dart';
import 'agents_screen.dart';

/// "Agents in this chat": the chat's off switch, every agent with its state
/// here and where that state comes from, the cost of a reply, what the agents
/// did around the last one, and the way to the run log and the library.
Future<void> showChatAgentsSheet(BuildContext context, String charId) =>
    GlazeBottomSheet.show<void>(
      context,
      title: 'agents_chat_title'.tr(),
      child: ChatAgentsSheet(charId: charId),
    );

class ChatAgentsSheet extends ConsumerWidget {
  final String charId;

  const ChatAgentsSheet({super.key, required this.charId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(
      chatProvider(charId).select((s) => s.value?.session),
    );
    if (session == null) return const SizedBox(height: 120);
    final off = agentsOffInSession(session.sessionVars);
    final entries =
        ref
            .watch(chatAgentsProvider((charId: charId, sessionId: session.id)))
            .value ??
        const <ChatAgentEntry>[];
    final active = [
      for (final entry in entries)
        if (entry.state.enabled && !off) entry.agent,
    ];
    final cost = agentTurnCost(active);
    final running = {
      for (final entry in ref.watch(runningAgentsProvider(charId))) entry.id,
    };
    final lastTurn = runsOfLastTurn(
      ref.watch(agentRunsProvider(session.id)).value ?? const [],
      session.messages,
    );
    final repo = ref.read(agentBindingRepoProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MenuGroup(
          items: [
            MenuSwitchItem(
              label: 'agents_chat_master'.tr(),
              description: 'agents_chat_master_desc'.tr(),
              value: !off,
              onChanged: (v) =>
                  ref.read(chatProvider(charId).notifier).setAgentsOff(!v),
            ),
          ],
        ),
        if (active.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              [
                'agents_cost'.tr(args: [formatRequestCount(cost.requests)]),
                if (cost.instructionTokens > 0)
                  'agents_cost_tokens'.tr(args: ['${cost.instructionTokens}']),
                if (cost.blocking > 0)
                  'agents_cost_delay'.tr(args: ['${cost.blocking}']),
              ].join(' · '),
              style: TextStyle(
                fontSize: 13,
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ),
        MenuGroup(
          items: [
            for (final entry in entries)
              MenuItem(
                icon: agentPhaseIcon(entry.agent.phase),
                label: entry.agent.displayName,
                subtitle: running.contains(entry.agent.id)
                    ? 'agents_running'.tr()
                    : [
                        agentPhaseLabel(entry.agent.phase),
                        agentSourceLabel(entry.state.source),
                        if (entry.state.enabled && !off)
                          ?agentIdleReason(entry.agent, active),
                      ].join(' · '),
                trailing: GlazeSwitch(
                  value: entry.state.enabled,
                  onChanged: off
                      ? null
                      : (v) => repo.set(
                          agentId: entry.agent.id,
                          scope: AgentBindingScope.chat,
                          targetId: session.id,
                          enabled: v,
                        ),
                ),
                onTap: () => _showEntryMenu(
                  context,
                  ref,
                  entry,
                  sessionId: session.id,
                  canRun: !off && !running.contains(entry.agent.id),
                ),
              ),
          ],
        ),
        if (lastTurn.isNotEmpty)
          MenuGroup(
            header: 'agents_last_turn'.tr(),
            description: _totals(lastTurn),
            items: [
              for (final run in lastTurn)
                MenuItem(
                  icon: run.ok
                      ? agentPhaseIcon(run.phase)
                      : Icons.error_outline,
                  label: run.agentName.isEmpty ? run.agentId : run.agentName,
                  subtitle: run.ok
                      ? agentRunStats(run)
                      : run.error ?? 'agents_run_error'.tr(),
                  onTap: () => showAgentRunLogSheet(context, session.id),
                ),
            ],
          ),
        MenuGroup(
          items: [
            MenuItem(
              icon: Icons.receipt_long_outlined,
              label: 'agents_run_log'.tr(),
              onTap: () => showAgentRunLogSheet(context, session.id),
            ),
            MenuItem(
              icon: Icons.smart_toy_outlined,
              label: 'agents_open_library'.tr(),
              onTap: () => showAgentsSheet(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  /// Tokens and time of all [runs] together.
  static String _totals(List<AgentRun> runs) => 'agents_last_turn_total'.tr(
    args: [
      '${runs.fold<int>(0, (sum, r) => sum + r.promptTokens + r.completionTokens)}',
      (runs.fold<int>(0, (sum, r) => sum + r.durationMs) / 1000)
          .toStringAsFixed(1),
    ],
  );

  void _showEntryMenu(
    BuildContext context,
    WidgetRef ref,
    ChatAgentEntry entry, {
    required String sessionId,
    required bool canRun,
  }) {
    final agent = entry.agent;
    final repo = ref.read(agentBindingRepoProvider);
    final notifier = ref.read(chatProvider(charId).notifier);
    // Card Rewriter reads what the Tracker settled and has no run of its own.
    final runnable =
        canRun && agent.resultType != AgentResultType.cardUpdateProposal;
    GlazeBottomSheet.show<void>(
      context,
      title: agent.displayName,
      items: [
        if (runnable)
          BottomSheetItem(
            icon: Icons.play_arrow_outlined,
            label: 'agents_run_now'.tr(),
            hint: agent.phase == AgentPhase.postProcessing
                ? 'agents_run_now_post_hint'.tr()
                : 'agents_run_now_hint'.tr(),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              unawaited(_runNow(notifier, agent));
            },
          ),
        if (entry.state.source == AgentStateSource.chat)
          BottomSheetItem(
            icon: Icons.undo,
            label: 'agents_chat_reset'.tr(),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              repo.set(
                agentId: agent.id,
                scope: AgentBindingScope.chat,
                targetId: sessionId,
                enabled: null,
              );
            },
          ),
        BottomSheetItem(
          icon: Icons.edit_outlined,
          label: 'agents_edit'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            showAgentsSheet(context, editId: agent.id);
          },
        ),
      ],
    );
  }

  /// The sheet may be closed long before the agent answers, so the result is
  /// told without its context.
  static Future<void> _runNow(
    ChatNotifier notifier,
    AgentDefinition agent,
  ) async {
    final outcome = await notifier.runAgentNow(agent);
    final message = switch (outcome) {
      AgentRunNowOutcome.done => 'agents_run_now_done',
      AgentRunNowOutcome.failed => 'agents_run_now_failed',
      AgentRunNowOutcome.busy => 'agents_run_now_busy',
      AgentRunNowOutcome.noReply => 'agents_run_now_no_reply',
      AgentRunNowOutcome.shown => null,
    };
    if (message == null) return;
    GlazeToast.showWithoutContext(
      message.tr(args: [agent.displayName]),
      isError: outcome == AgentRunNowOutcome.failed,
    );
  }
}
