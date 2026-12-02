part of '../app_db.dart';

extension _AppDatabaseLegacyEmbeddingBlobs on AppDatabase {
  Future<void> _repairLegacyEmbeddingBlobs() async {
    // Old backup restores wrote JSON arrays into this BLOB column. Page by
    // rowid and decode away from the UI isolate: a single row can exceed 1 MB.
    int? lastRowId;
    while (true) {
      final rows = await customSelect(
        "SELECT rowid AS legacy_rowid, vectors_blob FROM embeddings "
        "WHERE typeof(vectors_blob) = 'text' "
        "${lastRowId == null ? '' : 'AND rowid > ? '}ORDER BY rowid LIMIT 16",
        variables: [if (lastRowId != null) Variable<int>(lastRowId)],
      ).get();
      if (rows.isEmpty) return;

      final payloads = [
        for (final row in rows) row.read<String>('vectors_blob'),
      ];
      final blobs = await compute(_decodeLegacyEmbeddingBlobs, payloads);
      // A restart can safely resume: completed rows are no longer TEXT.
      await batch((batch) {
        for (var i = 0; i < rows.length; i++) {
          batch.customStatement(
            'UPDATE embeddings SET vectors_blob = ? WHERE rowid = ?',
            [blobs[i], rows[i].read<int>('legacy_rowid')],
          );
        }
      });
      lastRowId = rows.last.read<int>('legacy_rowid');
    }
  }
}

List<Uint8List?> _decodeLegacyEmbeddingBlobs(List<String> payloads) =>
    payloads.map(vectorBlobFromBackup).toList();
