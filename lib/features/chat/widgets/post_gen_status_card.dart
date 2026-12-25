import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/post_gen_status_provider.dart';
import '../chrome/chat_chrome_channel.dart';
import 'chat_status_card_shell.dart';

/// Longest a post-generation task may advertise itself as running.
///
/// Every stage clears its own status, but each of those paths needs a mounted
/// ref. When the owning ref goes away mid-run nobody is left to write the
/// terminal state and the card would spin forever. The bound is generous on
/// purpose: an aux call may retry three times against a three-minute timeout,
/// so anything past this window is a stranded indicator, not slow work.
const Duration kPostGenRunningWatchdog = Duration(minutes: 12);

/// Floating card shown at the top of the chat while post-generation tasks
/// (Ledger, Card Rewriter, and extension blocks) are running. Auto-dismisses
/// 2.5s after the last task completes, and can always be dismissed by hand
/// while running so a stranded indicator never blocks the chat header.
class PostGenStatusCard extends ConsumerStatefulWidget {
  const PostGenStatusCard({
    super.key,
    required this.channel,
    required this.sessionId,
  });

  /// The chat chrome the card is drawn in.
  final ChatChromeChannel channel;
  final String? sessionId;

  @override
  ConsumerState<PostGenStatusCard> createState() => _PostGenStatusCardState();
}

class _PostGenStatusCardState extends ConsumerState<PostGenStatusCard> {
  PostGenTaskPhase? _lastSeenPhase;
  PostGenTask? _lastSeenTask;
  Timer? _watchdog;

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch<PostGenStatusState>(postGenStatusProvider);
    final cs = Theme.of(context).colorScheme;

    if (state.phase == PostGenTaskPhase.idle ||
        state.task == PostGenTask.none ||
        state.sessionId != widget.sessionId) {
      _lastSeenPhase = null;
      _lastSeenTask = null;
      _watchdog?.cancel();
      _watchdog = null;
      return const SizedBox.shrink();
    }

    // Detect transitions: when either the phase or the task changes we
    // may need to (re)schedule the auto-dismiss.  Without tracking the
    // task, completing a second post-gen task while the card still shows the
    // first task's `done` phase would skip the dismiss timer — leaving the
    // later completion card stuck.
    if (_lastSeenPhase != state.phase || _lastSeenTask != state.task) {
      _lastSeenPhase = state.phase;
      _lastSeenTask = state.task;
      if (state.phase == PostGenTaskPhase.done ||
          state.phase == PostGenTaskPhase.error) {
        _scheduleAutoDismiss(state);
      } else if (state.phase == PostGenTaskPhase.running) {
        _scheduleWatchdog(state);
      }
    }

    final (keyPrefix, runningIcon) = switch (state.task) {
      PostGenTask.ledgerReconciliation => (
        'post_gen_reconcile',
        Icons.fact_check_outlined,
      ),
      PostGenTask.ledger => ('post_gen_tracker', Icons.menu_book_outlined),
      PostGenTask.cardEvolutionObservation => (
        'post_gen_observations',
        Icons.manage_search_outlined,
      ),
      PostGenTask.cardRewriter => (
        'post_gen_card',
        Icons.auto_fix_high_outlined,
      ),
      PostGenTask.extBlocks => (
        'post_gen_ext_blocks',
        Icons.extension_outlined,
      ),
      PostGenTask.none => ('', Icons.circle_outlined),
    };
    final (suffix, icon, accent) = switch (state.phase) {
      PostGenTaskPhase.running => ('running', runningIcon, cs.primary),
      PostGenTaskPhase.done => (
        'done',
        Icons.check_circle_outline,
        Colors.green,
      ),
      _ => ('failed', Icons.error_outline, Colors.redAccent),
    };
    final showSpinner = state.phase == PostGenTaskPhase.running;
    final label = state.detail ?? '${keyPrefix}_$suffix'.tr();

    return ChatStatusCardShell(
      channel: widget.channel,
      slot: 'statusPostGen',
      label: label,
      icon: icon,
      accent: accent,
      showSpinner: showSpinner,
      action: showSpinner
          ? ChatStatusCardAction(
              icon: Icons.close,
              tooltip: 'post_gen_hide'.tr(),
              size: 16,
              // Hides the indicator only. The underlying task keeps running and
              // is cancelled from its own control, so this can never leave the
              // pipeline in a half-stopped state.
              onPressed: _dismissRunning,
            )
          : null,
    );
  }

  void _scheduleAutoDismiss(PostGenStatusState expected) {
    _watchdog?.cancel();
    _watchdog = null;
    Future<void>.delayed(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      final current = ref.read(postGenStatusProvider);
      if (identical(current, expected)) {
        ref.read(postGenStatusProvider.notifier).state =
            const PostGenStatusState.idle();
      }
    });
  }

  /// Clears a running status that nobody is left to finish.
  ///
  /// Compares logically rather than by identity: the stranded state is the very
  /// object we saw, but an equal-valued replacement is just as stuck, and the
  /// point of the watchdog is that its owner is already gone.
  void _scheduleWatchdog(PostGenStatusState expected) {
    _watchdog?.cancel();
    _watchdog = Timer(kPostGenRunningWatchdog, () {
      if (!mounted) return;
      final current = ref.read(postGenStatusProvider);
      if (current.phase != PostGenTaskPhase.running ||
          current.sessionId != expected.sessionId ||
          current.task != expected.task) {
        return;
      }
      debugPrint(
        '[PostGenStatus] watchdog cleared stranded ${expected.task.name} '
        'session=${expected.sessionId}',
      );
      ref.read(postGenStatusProvider.notifier).state =
          const PostGenStatusState.idle();
    });
  }

  void _dismissRunning() {
    _watchdog?.cancel();
    _watchdog = null;
    ref.read(postGenStatusProvider.notifier).state =
        const PostGenStatusState.idle();
  }
}
