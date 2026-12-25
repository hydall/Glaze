import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/repositories/embedding_repo.dart';
import '../../../core/state/vector_rebuild_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_action_button.dart';
import '../../../shared/widgets/glaze_toast.dart';
import '../../../shared/widgets/menu_group.dart';
import 'vector_rebuild_options.dart';

/// Starts a rebuild with the options the screen holds. [clearExisting] makes
/// it a reindex: the selected sources' vectors are deleted first.
Future<void> startVectorRebuild(
  BuildContext context,
  WidgetRef ref, {
  bool clearExisting = false,
}) async {
  final options = ref.read(vectorRebuildOptionsProvider);
  if (options.sources.isEmpty) {
    GlazeToast.show(context, 'vector_error_select_source'.tr());
    return;
  }
  await ref
      .read(vectorRebuildControllerProvider.notifier)
      .start(options.toRequest(clearExisting: clearExisting));
}

/// Re-embeds stored vectors after the embedding model or its dimensions
/// changed: what is stale, one button to rebuild it, and the run's progress
/// with its pause and cancel controls. What the run covers and how fast it
/// goes is `VectorRebuildOptionsGroup`, in the Advanced section.
class VectorRebuildGroup extends ConsumerWidget {
  const VectorRebuildGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vectorRebuildControllerProvider);
    final stats = ref.watch(embeddingStaleStatsProvider);
    // Holds the options for as long as the screen is open: the Advanced
    // section that edits them is unmounted whenever it is folded.
    ref.watch(vectorRebuildOptionsProvider);
    final running = state.isRunning || state.isPaused;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuGroup(
          compact: true,
          header: 'vector_rebuild_title'.tr(),
          description: 'vector_rebuild_desc'.tr(),
          items: [_buildStatsItem(context, ref, stats)],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (running ||
                  state.status == VectorRebuildStatus.completed ||
                  state.status == VectorRebuildStatus.error)
                _buildProgress(context, state),
              if (running)
                _buildRunControls(ref, state)
              else
                GlazeActionButton(
                  icon: Icons.sync_rounded,
                  label: 'vector_rebuild_start'.tr(),
                  tone: GlazeActionTone.primary,
                  expand: true,
                  onTap: () => startVectorRebuild(context, ref),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// How many stored vectors no longer match the current embedding config.
  /// Tapping re-checks.
  Widget _buildStatsItem(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<EmbeddingStaleStats> stats,
  ) {
    final value = stats.value;
    final stale = value?.stale ?? 0;
    final total = value?.total ?? 0;
    final subtitle = [
      if (value != null && value.bySource.isNotEmpty)
        value.bySource.entries.map((e) => '${e.key}: ${e.value}').join(' • '),
      if ((value?.missingMetadata ?? 0) > 0)
        'vector_rebuild_missing_metadata'.tr(
          namedArgs: {'count': '${value!.missingMetadata}'},
        ),
    ].join('\n');
    return MenuItem(
      icon: stale > 0
          ? Icons.warning_amber_rounded
          : Icons.check_circle_outline,
      label: stats.isLoading
          ? 'vector_rebuild_checking'.tr()
          : stale > 0
          ? 'vector_rebuild_stale'.tr(
              namedArgs: {'stale': '$stale', 'total': '$total'},
            )
          : 'vector_rebuild_up_to_date'.tr(namedArgs: {'total': '$total'}),
      subtitle: subtitle.isEmpty ? null : subtitle,
      trailing: Icon(
        Icons.refresh_rounded,
        size: 20,
        color: context.cs.onSurfaceVariant,
      ),
      onTap: () => ref.invalidate(embeddingStaleStatsProvider),
    );
  }

  Widget _buildProgress(BuildContext context, VectorRebuildState state) {
    final style = TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: state.progress.clamp(0, 1),
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'vector_rebuild_progress'.tr(
              namedArgs: {
                'current': '${state.current}',
                'total': '${state.total}',
                'indexed': '${state.indexed}',
                'skipped': '${state.skipped}',
                'failed': '${state.failed}',
              },
            ),
            style: style,
          ),
          if (state.currentLabel.isNotEmpty)
            Text(
              state.currentLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          if (state.message.isNotEmpty) Text(state.message, style: style),
        ],
      ),
    );
  }

  Widget _buildRunControls(WidgetRef ref, VectorRebuildState state) {
    final controller = ref.read(vectorRebuildControllerProvider.notifier);
    return Row(
      children: [
        Expanded(
          child: GlazeActionButton(
            icon: state.isPaused
                ? Icons.play_arrow_rounded
                : Icons.pause_rounded,
            label: state.isPaused
                ? 'vector_rebuild_resume'.tr()
                : 'vector_rebuild_pause'.tr(),
            tone: GlazeActionTone.neutral,
            expand: true,
            onTap: state.isPaused ? controller.resume : controller.pause,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GlazeActionButton(
            icon: Icons.stop_rounded,
            label: 'btn_cancel'.tr(),
            tone: GlazeActionTone.destructive,
            expand: true,
            onTap: controller.cancel,
          ),
        ),
      ],
    );
  }
}
