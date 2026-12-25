import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/llm/lorebook_vector_status.dart';
import '../../../core/models/lorebook.dart';
import '../../../core/state/lorebook_auto_index_provider.dart';
import '../../../core/state/lorebook_provider.dart';
import '../../../core/state/lorebook_vector_status_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../lorebook_vector_actions.dart';
import 'lorebook_search_type.dart';

/// Says whether [lorebook] can be found by meaning; [onFix] is called on tap
/// when there is something to fix. Takes no room while lorebooks search by
/// keywords only.
class LorebookVectorBadge extends ConsumerWidget {
  final Lorebook lorebook;

  /// Null while the rows are being selected: the tap belongs to the row then.
  final ValueChanged<LorebookVectorStatus>? onFix;

  const LorebookVectorBadge({super.key, required this.lorebook, this.onFix});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = lorebook.id;
    final running =
        ref.watch(lorebookIndexingProvider.select((s) => s.contains(id))) ||
        ref.watch(lorebookAutoIndexerProvider.select((s) => s.contains(id)));
    final status =
        ref.watch(lorebookVectorStatusProvider(id)).value ??
        LorebookVectorStatus.none;
    if (status.state == LorebookVectorState.none) {
      return const SizedBox.shrink();
    }

    // Without vectors a book is silent in vector-only search; with keywords
    // on it still works, so there it is only a hint.
    final vectorOnly =
        ref.watch(lorebookSettingsProvider.select((s) => s.searchType)) ==
        'vector';
    final muted = context.cs.onSurfaceVariant;
    final (icon, label, color) = running
        ? (Icons.sync_rounded, 'lorebook_vectors_running', muted)
        : switch (status.state) {
            LorebookVectorState.ready => (
              Icons.check_rounded,
              'lorebook_vectors_ready',
              Colors.green,
            ),
            LorebookVectorState.stale => (
              Icons.update_rounded,
              'lorebook_vectors_stale',
              Colors.orange,
            ),
            _ => (
              Icons.hub_outlined,
              'lorebook_vectors_missing',
              vectorOnly ? Colors.orange : muted,
            ),
          };

    final onFix = running || status.pending == 0 ? null : this.onFix;
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: 8,
        // A little more to hit when it is a button.
        vertical: onFix == null ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
    if (onFix == null) return pill;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      mouseCursor: SystemMouseCursors.click,
      onTap: () => onFix(status),
      child: pill,
    );
  }
}

/// Explains the vector status of [lorebook] and offers what to do about it.
/// [context] and [ref] are the screen's: the row that was tapped may be gone
/// by the time the vectors are written.
void showLorebookVectorSheet(
  BuildContext context,
  WidgetRef ref, {
  required Lorebook lorebook,
  required LorebookVectorStatus status,
}) {
  final vectorOnly = ref.read(lorebookSettingsProvider).searchType == 'vector';
  void close() => Navigator.of(context, rootNavigator: true).pop();
  final missing = status.state == LorebookVectorState.missing;
  GlazeBottomSheet.show<void>(
    context,
    title: lorebook.name,
    bigInfo: BottomSheetBigInfo(
      icon: missing ? Icons.hub_outlined : Icons.update_rounded,
      description:
          (!missing
                  ? 'lorebook_vectors_stale_desc'
                  : vectorOnly
                  ? 'lorebook_vectors_missing_vector_desc'
                  : 'lorebook_vectors_missing_desc')
              .tr(),
    ),
    items: [
      BottomSheetItem(
        label: (missing ? 'lorebook_vectors_create' : 'lorebook_vectors_update')
            .tr(namedArgs: {'count': '${status.pending}'}),
        hint: 'lorebook_vectors_cost_hint'.tr(),
        icon: Icons.hub_rounded,
        onTap: () {
          close();
          unawaited(
            vectorizeLorebook(
              context,
              ref,
              lorebookId: lorebook.id,
              vectorizeAll: status.needsVectorizeAll,
            ),
          );
        },
      ),
      // Leaving a book to keywords only means something while they work.
      if (vectorOnly)
        BottomSheetItem(
          label: 'lorebook_vectors_use_both'.tr(),
          hint: 'lorebook_vectors_use_both_hint'.tr(),
          icon: Icons.key_rounded,
          onTap: () {
            close();
            updateLorebookSettings(
              ref,
              ref.read(lorebookSettingsProvider).copyWith(searchType: 'both'),
            );
          },
        )
      else
        BottomSheetItem(
          label: 'lorebook_vectors_keep_keys'.tr(),
          hint: 'lorebook_vectors_keep_keys_hint'.tr(),
          icon: Icons.key_rounded,
          onTap: () {
            close();
            unawaited(keepLorebookOnKeywords(ref, lorebook.id));
          },
        ),
    ],
  );
}
