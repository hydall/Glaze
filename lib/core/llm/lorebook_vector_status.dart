import '../models/lorebook.dart';
import '../utils/cast_helpers.dart';
import 'lorebook_embedding_service.dart';
import 'lorebook_embedding_text.dart';

/// Where a lorebook stands with semantic search.
enum LorebookVectorState {
  /// Nothing to say: the book has vector search off, or no entry of it could
  /// be embedded.
  none,

  /// No entry can be found by meaning yet.
  missing,

  /// Some vectors are missing, failed, or describe an older text or model.
  stale,

  /// Every entry that should have a vector has a current one.
  ready,
}

/// What is known about one stored vector without loading the vector itself.
class StoredVectorInfo {
  final String entryId;
  final String textHash;
  final String? modelSignature;
  final bool usable;

  const StoredVectorInfo({
    required this.entryId,
    required this.textHash,
    required this.modelSignature,
    required this.usable,
  });
}

class LorebookVectorStatus {
  final LorebookVectorState state;

  /// How many entries an indexing run would embed.
  final int pending;

  /// The book has to embed all of its entries for that: today none of the
  /// ones a keyword triggers is picked for vector search.
  final bool needsVectorizeAll;

  const LorebookVectorStatus({
    required this.state,
    this.pending = 0,
    this.needsVectorizeAll = false,
  });

  static const none = LorebookVectorStatus(state: LorebookVectorState.none);
}

/// Compares a book with its stored vectors. The expected fingerprints are
/// hashed once on construction, so [evaluate] is cheap to repeat while an
/// indexing run writes vectors.
class LorebookVectorCheck {
  final String _bookId;
  final bool _vectorOnly;
  final bool _enabled;

  /// Fingerprint by entry id, for every entry that could be embedded.
  final Map<String, String> _candidates = {};

  /// The ones the book's settings already pick.
  final Set<String> _picked = {};
  bool _picksKeyedEntries = false;

  /// [vectorOnly]: keywords are off, so an entry without a vector is never
  /// found and the whole book has to be embedded.
  LorebookVectorCheck(Lorebook book, {required bool vectorOnly})
    // ignore: prefer_initializing_formals
    : _vectorOnly = vectorOnly,
      _bookId = book.id,
      _enabled = book.settings?.vectorSearchEnabled ?? true {
    if (!_enabled) return;
    final all = book.settings?.vectorizeAllEntries ?? false;
    for (final entry in book.entries) {
      if (!isLorebookEntryIndexable(entry, vectorizeAll: true)) continue;
      final text = lorebookEmbeddingText(entry, book.settings?.embeddingTarget);
      if (text.trim().isEmpty) continue;
      _candidates[entry.id] = computeHash(
        LorebookEmbeddingService.buildEmbeddingFingerprint(entry, text),
      );
      final pool = lorebookVectorPoolFor(entry, vectorizeAll: all);
      if (pool == LorebookVectorPool.none) continue;
      _picked.add(entry.id);
      if (pool == LorebookVectorPool.main) _picksKeyedEntries = true;
    }
  }

  LorebookVectorStatus evaluate(
    Iterable<StoredVectorInfo> stored,
    String modelSignature,
  ) {
    if (_candidates.isEmpty) return LorebookVectorStatus.none;
    final byId = {for (final row in stored) row.entryId: row};
    StoredVectorInfo? row(String id) => byId['${_bookId}_$id'];
    bool current(String id) {
      final info = row(id);
      return info != null &&
          info.usable &&
          info.textHash == _candidates[id] &&
          info.modelSignature == modelSignature;
    }

    final partial = _picked.length < _candidates.length;
    // Entries picked by hand are the user's choice while keywords cover the
    // rest. Keyless ones are in the index by default, so on their own they
    // only count as a choice once they have been embedded.
    final chosen =
        !partial ||
        (!_vectorOnly &&
            (_picksKeyedEntries ||
                (_picked.isNotEmpty && _picked.every(current))));
    final wanted = chosen ? _picked : _candidates.keys.toSet();
    final pending = wanted.where((id) => !current(id)).length;
    if (pending == 0) {
      return const LorebookVectorStatus(state: LorebookVectorState.ready);
    }
    final any = wanted.any((id) => row(id)?.usable ?? false);
    return LorebookVectorStatus(
      state: any ? LorebookVectorState.stale : LorebookVectorState.missing,
      pending: pending,
      needsVectorizeAll: !chosen,
    );
  }
}
