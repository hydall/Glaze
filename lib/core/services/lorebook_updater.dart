import '../models/lorebook.dart';
import '../utils/id_generator.dart';
import '../utils/time_helpers.dart';

/// Result of merging an incoming lorebook file onto an existing [Lorebook].
class LorebookMergeResult {
  final Lorebook lorebook;
  final int matchedCount;
  final int addedCount;
  final int removedCount;
  final Set<String> removedEntryIds;

  /// Kept entries whose text changed: their embeddings describe the old text.
  final Set<String> changedEntryIds;

  const LorebookMergeResult({
    required this.lorebook,
    required this.matchedCount,
    required this.addedCount,
    required this.removedCount,
    required this.removedEntryIds,
    this.changedEntryIds = const {},
  });
}

String _normalizeComment(String comment) => comment.trim().toLowerCase();

String _keysSignature(List<String> keys) {
  final normalized =
      keys
          .map((k) => k.trim().toLowerCase())
          .where((k) => k.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
  return normalized.join('\u0000');
}

/// Matches each entry in [incoming] to at most one entry in [existing] using a
/// four-pass strategy so both stable UIDs and renumbered exports resolve
/// reliably:
///
/// 1. Same `id` AND matching normalized `comment` (or both comments empty).
/// 2. Matching non-empty normalized `comment` (handles renumbered UIDs).
/// 3. Same `id` (handles renamed entries whose UID stayed the same).
/// 4. Matching normalized sorted `keys` for unnamed entries.
///
/// Returns a list aligned with [incoming] where each slot holds the matched
/// existing entry index, or `null` for a brand-new entry.
List<int?> _matchIncomingEntries(
  List<LorebookEntry> existing,
  List<LorebookEntry> incoming,
) {
  final matchedExistingIndex = List<int?>.filled(incoming.length, null);
  final usedExisting = List<bool>.filled(existing.length, false);

  final existingById = <String, List<int>>{};
  final existingByComment = <String, List<int>>{};
  final existingByKeys = <String, List<int>>{};

  for (var i = 0; i < existing.length; i++) {
    final e = existing[i];
    if (e.id.isNotEmpty) {
      existingById.putIfAbsent(e.id, () => <int>[]).add(i);
    }
    final comment = _normalizeComment(e.comment);
    if (comment.isNotEmpty) {
      existingByComment.putIfAbsent(comment, () => <int>[]).add(i);
    } else {
      final sig = _keysSignature(e.keys);
      if (sig.isNotEmpty) {
        existingByKeys.putIfAbsent(sig, () => <int>[]).add(i);
      }
    }
  }

  int? claimFirst(
    List<int>? candidates, [
    bool Function(LorebookEntry e)? predicate,
  ]) {
    if (candidates == null) return null;
    for (final idx in candidates) {
      if (usedExisting[idx]) continue;
      if (predicate != null && !predicate(existing[idx])) continue;
      usedExisting[idx] = true;
      return idx;
    }
    return null;
  }

  // Pass 1: Same id AND matching normalized comment (including both empty).
  for (var i = 0; i < incoming.length; i++) {
    final inc = incoming[i];
    if (inc.id.isEmpty) continue;
    final incComment = _normalizeComment(inc.comment);
    matchedExistingIndex[i] = claimFirst(
      existingById[inc.id],
      (e) => _normalizeComment(e.comment) == incComment,
    );
  }

  // Pass 2: Matching non-empty normalized comment (handles renumbered UIDs).
  for (var i = 0; i < incoming.length; i++) {
    if (matchedExistingIndex[i] != null) continue;
    final incComment = _normalizeComment(incoming[i].comment);
    if (incComment.isEmpty) continue;
    matchedExistingIndex[i] = claimFirst(existingByComment[incComment]);
  }

  // Pass 3: Same id (handles renamed entries whose UID did not change).
  for (var i = 0; i < incoming.length; i++) {
    if (matchedExistingIndex[i] != null) continue;
    final incId = incoming[i].id;
    if (incId.isEmpty) continue;
    matchedExistingIndex[i] = claimFirst(existingById[incId]);
  }

  // Pass 4: Matching sorted keys for unnamed entries.
  for (var i = 0; i < incoming.length; i++) {
    if (matchedExistingIndex[i] != null) continue;
    if (_normalizeComment(incoming[i].comment).isNotEmpty) continue;
    final sig = _keysSignature(incoming[i].keys);
    if (sig.isEmpty) continue;
    matchedExistingIndex[i] = claimFirst(existingByKeys[sig]);
  }

  return matchedExistingIndex;
}

/// Replaces [existing]'s content from [incoming] in place while preserving its
/// identity (`id`), global toggle (`enabled`), activation scope/target, and
/// existing book settings when [incoming] omits them.
///
/// When [preserveEntryEnabled] is true, every incoming entry that matches an
/// existing entry keeps the existing entry's `enabled` state; brand-new entries
/// keep their `enabled` state from [incoming].
LorebookMergeResult mergeUpdatedLorebook(
  Lorebook existing,
  Lorebook incoming, {
  bool preserveEntryEnabled = true,
  int? updatedAt,
}) {
  final matches = _matchIncomingEntries(existing.entries, incoming.entries);
  final mergedEntries = <LorebookEntry>[];
  final keptExistingIndices = <int>{};
  final changedEntryIds = <String>{};
  var matchedCount = 0;
  var addedCount = 0;

  // A matched entry keeps the id it already has: embeddings and anything else
  // keyed on it stay attached to the same entry even when the file numbers its
  // entries differently. New entries take the file's id unless that id is
  // already in use here.
  final usedIds = <String>{
    for (var i = 0; i < incoming.entries.length; i++)
      if (matches[i] != null) existing.entries[matches[i]!].id,
  };

  for (var i = 0; i < incoming.entries.length; i++) {
    final inc = incoming.entries[i];
    final matchIdx = matches[i];
    if (matchIdx != null) {
      matchedCount++;
      keptExistingIndices.add(matchIdx);
      final prev = existing.entries[matchIdx];
      if (prev.content != inc.content) changedEntryIds.add(prev.id);
      mergedEntries.add(
        inc.copyWith(
          id: prev.id,
          enabled: preserveEntryEnabled ? prev.enabled : inc.enabled,
        ),
      );
    } else {
      addedCount++;
      final id = inc.id.isEmpty || usedIds.contains(inc.id)
          ? generateId()
          : inc.id;
      usedIds.add(id);
      mergedEntries.add(id == inc.id ? inc : inc.copyWith(id: id));
    }
  }

  final mergedIds = {for (final e in mergedEntries) e.id};
  final removedEntryIds = <String>{
    for (final e in existing.entries)
      if (!mergedIds.contains(e.id)) e.id,
  };
  final removedCount = existing.entries.length - keptExistingIndices.length;

  final incomingName = incoming.name.trim();
  final merged = existing.copyWith(
    name: incomingName.isNotEmpty ? incomingName : existing.name,
    description: incoming.description.isNotEmpty
        ? incoming.description
        : existing.description,
    settings: incoming.settings ?? existing.settings,
    entries: mergedEntries,
    updatedAt: updatedAt ?? currentTimestampSeconds(),
  );

  return LorebookMergeResult(
    lorebook: merged,
    matchedCount: matchedCount,
    addedCount: addedCount,
    removedCount: removedCount,
    removedEntryIds: removedEntryIds,
    changedEntryIds: changedEntryIds,
  );
}
