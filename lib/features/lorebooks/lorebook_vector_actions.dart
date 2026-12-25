import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/llm/lorebook_embedding_service.dart';
import '../../core/llm/lorebook_embedding_text.dart';
import '../../core/models/lorebook.dart';
import '../../core/state/db_provider.dart';
import '../../core/state/lorebook_auto_index_provider.dart';
import '../../core/state/lorebook_embedding_provider.dart';
import '../../core/state/lorebook_provider.dart';
import '../../core/state/lorebook_vector_status_provider.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_toast.dart';
import 'widgets/vector_setup_gate.dart';

/// The vector index actions a lorebook or a set of its entries offers from
/// their menus: build the index now, or drop it.
///
/// Indexing only embeds what the book's settings put in the vector pool —
/// entries with vector search on, or every entry when the book vectorizes all
/// of them; the rest are counted as skipped.

/// Indexes [entries] of lorebook [lorebookId] (every entry of the book when
/// the caller passes them all). [force] re-embeds entries whose index is
/// still current. Returns false when nothing ran (no working embeddings).
Future<bool> indexLorebookVectors(
  BuildContext context,
  WidgetRef ref, {
  required String lorebookId,
  required List<LorebookEntry> entries,
  LorebookSettings? settings,
  bool force = false,
}) async {
  return indexLorebooksVectors(
    context,
    ref,
    jobs: [
      LorebookIndexJob(
        lorebookId: lorebookId,
        entries: entries,
        settings: settings,
      ),
    ],
    force: force,
  );
}

/// Gives lorebook [lorebookId] the vectors it lacks. [vectorizeAll] first
/// switches the book to embedding every entry of it.
Future<void> vectorizeLorebook(
  BuildContext context,
  WidgetRef ref, {
  required String lorebookId,
  required bool vectorizeAll,
}) async {
  // Checked before the book is changed, so a broken connection leaves it be.
  if (!await ensureVectorsReady(context, ref)) return;
  if (!context.mounted) return;
  final notifier = ref.read(lorebooksProvider.notifier);
  final autoIndexer = ref.read(lorebookAutoIndexerProvider.notifier);
  final Lorebook? book;
  if (vectorizeAll) {
    book = await notifier.updateSettings(
      lorebookId,
      (s) => s.copyWith(vectorizeAllEntries: true),
    );
    // Saving the book has already handed it to the background indexer; a
    // second run next to it would send every entry twice.
    if (autoIndexer.enabled) return;
  } else {
    book = await ref.read(lorebookRepoProvider).getById(lorebookId);
  }
  if (book == null || !context.mounted) return;
  await indexLorebooksVectors(context, ref, jobs: [LorebookIndexJob.of(book)]);
}

/// Turns vector search off for one book, which leaves it to its keywords.
Future<void> keepLorebookOnKeywords(WidgetRef ref, String lorebookId) => ref
    .read(lorebooksProvider.notifier)
    .updateSettings(lorebookId, (s) => s.copyWith(vectorSearchEnabled: false));

/// One book's share of an indexing run.
class LorebookIndexJob {
  final String lorebookId;
  final List<LorebookEntry> entries;
  final LorebookSettings? settings;

  const LorebookIndexJob({
    required this.lorebookId,
    required this.entries,
    this.settings,
  });

  factory LorebookIndexJob.of(Lorebook lb) => LorebookIndexJob(
    lorebookId: lb.id,
    entries: lb.entries,
    settings: lb.settings,
  );
}

/// Indexes every book in [jobs] one after another, then toasts the totals.
Future<bool> indexLorebooksVectors(
  BuildContext context,
  WidgetRef ref, {
  required List<LorebookIndexJob> jobs,
  bool force = false,
}) async {
  if (!await ensureVectorsReady(context, ref)) return false;
  if (!context.mounted) return false;
  // Read up front: the screen that started the run may close before it ends.
  final service = ref.read(lorebookEmbeddingServiceProvider);
  final config = ref.read(embeddingConfigProvider);

  final total = jobs.fold<int>(
    0,
    (sum, job) =>
        sum +
        job.entries
            .where(
              (e) => isLorebookEntryIndexable(
                e,
                vectorizeAll: job.settings?.vectorizeAllEntries ?? false,
              ),
            )
            .length,
  );
  if (total == 0) {
    GlazeToast.show(context, 'lorebook_index_nothing'.tr(), isWarning: true);
    return false;
  }
  GlazeToast.show(
    context,
    'index_progress'.tr(namedArgs: {'done': '0', 'total': '$total'}),
  );

  var indexed = 0, skipped = 0, failed = 0;
  var rateLimited = false;
  final running = ref.read(lorebookIndexingProvider.notifier);
  final ids = [for (final job in jobs) job.lorebookId];
  running.start(ids);
  try {
    for (final job in jobs) {
      final IndexResult result = await service.indexLorebookEntries(
        job.lorebookId,
        job.entries,
        config,
        forceReindex: force,
        embeddingTarget:
            job.settings?.embeddingTarget ?? LorebookEmbeddingTarget.content,
        vectorizeAll: job.settings?.vectorizeAllEntries ?? false,
      );
      indexed += result.indexed;
      skipped += result.skipped;
      failed += result.failed;
      if (result.rateLimited) {
        rateLimited = true;
        break;
      }
    }
  } finally {
    running.finish(ids);
  }

  final message = StringBuffer(
    'index_done'.tr(namedArgs: {'count': '$indexed'}),
  );
  if (skipped > 0) {
    message.write('index_skipped'.tr(namedArgs: {'skipped': '$skipped'}));
  }
  if (failed > 0) {
    message.write('index_failed'.tr(namedArgs: {'failed': '$failed'}));
  }
  GlazeToast.showWithoutContext(
    message.toString(),
    isWarning: failed > 0 || rateLimited,
  );
  return true;
}

/// Asks, then drops the vector index of every book in [lorebookIds].
/// [onDone] runs after the rows are gone.
void confirmDeleteLorebookIndexes(
  BuildContext context,
  WidgetRef ref, {
  required List<String> lorebookIds,
  VoidCallback? onDone,
}) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'action_delete_indexes'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.layers_clear_outlined,
      description: 'action_delete_indexes_confirm'.tr(),
    ),
    items: [
      BottomSheetItem(
        label: 'btn_delete'.tr(),
        isDestructive: true,
        centered: true,
        onTap: () async {
          Navigator.of(context, rootNavigator: true).pop();
          final service = ref.read(lorebookEmbeddingServiceProvider);
          for (final id in lorebookIds) {
            await service.clearLorebookEmbeddings(id);
          }
          onDone?.call();
          GlazeToast.showWithoutContext('lorebook_indexes_deleted'.tr());
        },
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

/// Drops the vector index of [entryIds] in lorebook [lorebookId].
Future<void> deleteLorebookEntryIndexes(
  WidgetRef ref, {
  required String lorebookId,
  required Iterable<String> entryIds,
}) async {
  final repo = ref.read(embeddingRepoProvider);
  for (final id in entryIds) {
    await repo.deleteByEntryId('${lorebookId}_$id');
  }
  GlazeToast.showWithoutContext('lorebook_indexes_deleted'.tr());
}
