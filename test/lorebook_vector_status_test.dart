import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/embedding_repo.dart';
import 'package:glaze_flutter/core/llm/lorebook_embedding_service.dart';
import 'package:glaze_flutter/core/llm/lorebook_vector_status.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/utils/cast_helpers.dart';

void main() {
  LorebookEntry entry(
    String id, {
    bool vector = false,
    bool keyless = false,
    bool constant = false,
    String? content,
  }) => LorebookEntry(
    id: id,
    keys: keyless ? const [] : [id],
    content: content ?? 'about $id',
    vectorSearch: vector,
    constant: constant,
  );

  StoredVectorInfo stored(
    LorebookEntry e, {
    String signature = 'm',
    bool usable = true,
  }) => StoredVectorInfo(
    entryId: 'b_${e.id}',
    textHash: computeHash(
      LorebookEmbeddingService.buildEmbeddingFingerprint(e, e.content),
    ),
    modelSignature: signature,
    usable: usable,
  );

  LorebookVectorStatus check(
    List<LorebookEntry> entries, {
    List<StoredVectorInfo> rows = const [],
    LorebookSettings? settings,
    bool vectorOnly = false,
  }) => LorebookVectorCheck(
    Lorebook(id: 'b', name: 'B', entries: entries, settings: settings),
    vectorOnly: vectorOnly,
  ).evaluate(rows, 'm');

  final a = entry('a'), b = entry('b');

  test('a plain book needs all of its entries embedded', () {
    final status = check([a, b, entry('c', constant: true)]);
    expect(status.state, LorebookVectorState.missing);
    // The always-active entry needs no search.
    expect((status.pending, status.needsVectorizeAll), (2, true));
  });

  test('says nothing about a book left to keywords or without entries', () {
    for (final status in [
      check([a], settings: const LorebookSettings(vectorSearchEnabled: false)),
      check(const []),
      check([entry('c', constant: true), entry('e', content: ' ')]),
    ]) {
      expect(status.state, LorebookVectorState.none);
    }
  });

  test('ready, then stale once a text or the model changes', () {
    const all = LorebookSettings(vectorizeAllEntries: true);
    final rows = [stored(a), stored(b)];
    expect(check([a, b], rows: rows, settings: all).pending, 0);
    expect(
      check([a, b], rows: rows, settings: all).state,
      LorebookVectorState.ready,
    );

    for (final status in [
      check([a, entry('b', content: 'new')], rows: rows, settings: all),
      check([a, b], rows: [stored(a)], settings: all),
      check([a, b], rows: [stored(a), stored(b, signature: 'x')], settings: all),
      check([a, b], rows: [stored(a), stored(b, usable: false)], settings: all),
    ]) {
      expect(status.state, LorebookVectorState.stale);
      expect((status.pending, status.needsVectorizeAll), (1, false));
    }
  });

  test('entries picked by hand are enough while keywords cover the rest', () {
    final picked = entry('p', vector: true);
    expect(
      check([a, picked], rows: [stored(picked)]).state,
      LorebookVectorState.ready,
    );
    final alone = check([a, picked], rows: [stored(picked)], vectorOnly: true);
    expect(alone.state, LorebookVectorState.stale);
    expect((alone.pending, alone.needsVectorizeAll), (1, true));
  });

  test('keyless entries are a choice only once embedded', () {
    final keyless = entry('k', keyless: true);
    final fresh = check([a, keyless]);
    expect((fresh.pending, fresh.needsVectorizeAll), (2, true));
    expect(
      check([a, keyless], rows: [stored(keyless)]).state,
      LorebookVectorState.ready,
    );
  });

  test('the repository reports vectors without loading them', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = EmbeddingRepo(db);
    await repo.putEmbeddingVector(
      entryId: 'b_a',
      sourceType: 'lorebook_entry',
      sourceId: 'b',
      vectors: const [
        [0.1, 0.2],
      ],
      textHash: 'h',
      retrievalMetadata: const {'embeddingSignature': 'm'},
    );
    await repo.putEmbeddingError(
      entryId: 'b_b',
      sourceType: 'lorebook_entry',
      sourceId: 'b',
      textHash: 'h2',
      error: const {'type': 'api_error'},
    );
    await repo.putEmbeddingVector(
      entryId: 'other_a',
      sourceType: 'lorebook_entry',
      sourceId: 'other',
      vectors: const [
        [0.1],
      ],
      textHash: 'h',
    );
    final rows = {
      for (final r in await repo.watchVectorInfo('lorebook_entry', 'b').first)
        r.entryId: (r.textHash, r.modelSignature, r.usable),
    };
    expect(rows, {'b_a': ('h', 'm', true), 'b_b': ('h2', null, false)});
  });
}
