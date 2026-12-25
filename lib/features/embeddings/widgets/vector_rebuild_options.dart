import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/llm/vector_rebuild_service.dart';

/// What the next vector rebuild covers and how fast it goes. Lives in a
/// provider because the button that starts the run and the options that shape
/// it sit in different groups of the Embeddings screen.
class VectorRebuildOptions {
  final Set<VectorRebuildSource> sources;
  final bool force;
  final int vectorsPerMinute;
  final int batchSize;

  const VectorRebuildOptions({
    this.sources = const {
      VectorRebuildSource.memoryBooks,
      VectorRebuildSource.lorebooks,
      VectorRebuildSource.rawChat,
    },
    this.force = false,
    this.vectorsPerMinute = 30,
    this.batchSize = 10,
  });

  VectorRebuildOptions copyWith({
    Set<VectorRebuildSource>? sources,
    bool? force,
    int? vectorsPerMinute,
    int? batchSize,
  }) => VectorRebuildOptions(
    sources: sources ?? this.sources,
    force: force ?? this.force,
    vectorsPerMinute: vectorsPerMinute ?? this.vectorsPerMinute,
    batchSize: batchSize ?? this.batchSize,
  );

  VectorRebuildRequest toRequest({bool clearExisting = false}) =>
      VectorRebuildRequest(
        sources: sources,
        vectorsPerMinute: vectorsPerMinute,
        batchSize: batchSize,
        forceReindex: force,
        clearExisting: clearExisting,
      );
}

class VectorRebuildOptionsNotifier extends Notifier<VectorRebuildOptions> {
  @override
  VectorRebuildOptions build() => const VectorRebuildOptions();

  void update(VectorRebuildOptions options) => state = options;

  void setSource(VectorRebuildSource source, bool enabled) =>
      state = state.copyWith(
        sources: enabled
            ? {...state.sources, source}
            : state.sources.difference({source}),
      );
}

/// Dropped with the screen, so every visit starts from the defaults.
final vectorRebuildOptionsProvider =
    NotifierProvider.autoDispose<
      VectorRebuildOptionsNotifier,
      VectorRebuildOptions
    >(VectorRebuildOptionsNotifier.new);
