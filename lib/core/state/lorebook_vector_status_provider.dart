import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../llm/embedding_service.dart';
import '../llm/lorebook_vector_status.dart';
import 'db_provider.dart';
import 'lorebook_embedding_provider.dart';
import 'lorebook_provider.dart';

/// Whether lorebooks search by meaning at all: a vector search type is picked
/// and there is a connection to run it on. Embeddings used for chat memory
/// alone do not count.
final lorebookVectorsInUseProvider = Provider<bool>(
  (ref) =>
      ref.watch(lorebookSettingsProvider.select((s) => s.searchType)) !=
          'keyword' &&
      ref.watch(embeddingConfiguredProvider),
);

/// The vector status of one lorebook, live while its vectors are written.
final lorebookVectorStatusProvider = StreamProvider.autoDispose
    .family<LorebookVectorStatus, String>((ref, lorebookId) {
      if (!ref.watch(lorebookVectorsInUseProvider)) {
        return Stream.value(LorebookVectorStatus.none);
      }
      final book = ref.watch(
        lorebooksProvider.select(
          (books) => books.value?.where((b) => b.id == lorebookId).firstOrNull,
        ),
      );
      if (book == null) return Stream.value(LorebookVectorStatus.none);
      final vectorOnly =
          ref.watch(lorebookSettingsProvider.select((s) => s.searchType)) ==
          'vector';
      final signature = embeddingModelSignature(
        ref.watch(embeddingConfigProvider),
      );
      final check = LorebookVectorCheck(book, vectorOnly: vectorOnly);
      return ref
          .watch(embeddingRepoProvider)
          .watchVectorInfo('lorebook_entry', lorebookId)
          .map((rows) => check.evaluate(rows, signature));
    });

/// Lorebooks an indexing run started by the user is working on. The
/// background indexer keeps its own set.
final lorebookIndexingProvider =
    NotifierProvider<LorebookIndexingNotifier, Set<String>>(
      LorebookIndexingNotifier.new,
    );

class LorebookIndexingNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void start(Iterable<String> ids) => state = {...state, ...ids};

  void finish(Iterable<String> ids) => state = state.difference(ids.toSet());
}
