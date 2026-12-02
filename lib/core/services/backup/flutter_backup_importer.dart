import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../features/plugins/services/plugin_snapshot.dart';
import '../../../features/plugins/services/plugin_store.dart';
import '../../db/app_db.dart';
import '../../db/repositories/session_lorebook_embedding_job_repo.dart';
import '../../llm/transport/endpoint_normalizer.dart';
import '../../models/studio_agent_codec.dart';
import '../../models/studio_preset_codec.dart';
import '../image_storage_service.dart';
import 'archive_stream.dart';
import 'backup_cancel.dart';
import 'backup_exporter.dart';
import 'backup_helpers.dart';
import 'backup_secrets.dart';

class FlutterBackupImporter extends BackupHelpers {
  static const int _batchSize = 500;

  /// Table entries larger than this are decompressed to a temp file and read
  /// back from disk instead of being materialised in memory.
  static const int _spillToDiskBytes = 8 * 1024 * 1024;

  @override
  final AppDatabase db;
  @override
  final ImageStorageService imageStorage;
  final ImportCancellationToken _cancel;
  final List<Map<String, dynamic>> _legacyStudioRuntimeRows = [];

  FlutterBackupImporter(this.db, this.imageStorage, [this._cancel = noCancel]);

  /// Whether the Glaze backup at [filePath] was written by a newer app than
  /// this one, so part of it may not come over. False when the file has no
  /// readable manifest; the import itself reports that.
  static bool isFromNewerApp(String filePath) {
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      for (final f in archive.files) {
        if (!f.isFile || f.name != 'manifest.json') continue;
        final manifest = jsonDecode(utf8.decode(f.readBytes()!));
        final version = manifest is Map ? manifest['schemaVersion'] : null;
        return version is int && version > BackupExporter.schemaVersion;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      input.closeSync();
    }
  }

  /// Imports a v2 Glaze backup (ZIP container with manifest.json and
  /// tables/*.jsonl). Streamed — file is never read fully into memory.
  Future<void> importFromZipFile(
    String filePath, {
    void Function(String stage)? onProgress,
  }) async {
    _legacyStudioRuntimeRows.clear();
    final input = InputFileStream(filePath);
    try {
      final archive = ZipDecoder().decodeStream(input);
      await _importFromZip(archive, onProgress: onProgress);
    } finally {
      _legacyStudioRuntimeRows.clear();
      await input.close();
    }
  }

  /// Imports a legacy v1 Glaze JSON-monolith. Kept for completeness but
  /// the service layer rejects v1 with a "please re-export" message.
  Future<void> importFromLegacyJson(
    Map<String, dynamic> data, {
    void Function(String stage)? onProgress,
  }) async {
    _legacyStudioRuntimeRows.clear();
    try {
      final tables = data['tables'] as Map<String, dynamic>?;
      if (tables == null) return;
      await _importTablesFromJson(tables, onProgress: onProgress);
      await restoreGalleryImages(data['gallery'] as Map<String, dynamic>?);
      await _restoreAvatars(data['avatars'] as Map<String, dynamic>?);
    } finally {
      _legacyStudioRuntimeRows.clear();
    }
  }

  Future<void> import(
    Map<String, dynamic> data, {
    void Function(String stage)? onProgress,
  }) => importFromLegacyJson(data, onProgress: onProgress);

  Future<void> _importFromZip(
    Archive archive, {
    void Function(String stage)? onProgress,
  }) async {
    final manifestEntry = archive.files.firstWhere(
      (f) => f.isFile && f.name == 'manifest.json',
      orElse: () => throw const FormatException(
        'Glaze backup is missing manifest.json — not a v2 backup',
      ),
    );
    final manifestJson =
        jsonDecode(utf8.decode(manifestEntry.readBytes()!))
            as Map<String, dynamic>;
    manifestEntry.clear();
    final schemaVersion = manifestJson['schemaVersion'] as int? ?? 0;
    final keysStripped = manifestJson[BackupSecrets.manifestFlag] == false;
    // Minimum supported schemaVersion is 2 (initial ZIP format).
    // v3 added extension_presets and info_blocks — older backups simply won't
    // have those JSONL files, leaving the tables empty after import (fine).
    if (schemaVersion < 2) {
      throw const FormatException(
        'Glaze backup schema is too old. Please re-export from the source app.',
      );
    }
    // A backup from a newer app (see [isFromNewerApp]) is restored as far as
    // this build understands it: tables and columns it does not have are
    // skipped below. The UI warns before the restore starts.

    final tableFiles = archive.files
        .where(
          (f) =>
              f.isFile &&
              f.name.startsWith('tables/') &&
              f.name.endsWith('.jsonl'),
        )
        .toList();
    final avatarFiles = archive.files
        .where((f) => f.isFile && f.name.startsWith('avatars/'))
        .toList();
    final galleryFiles = archive.files
        .where((f) => f.isFile && f.name.startsWith('gallery/'))
        .toList();
    final hasPlugins = manifestJson[BackupExporter.pluginsFlag] == true;

    // Pre-fetch existing columns.
    final existingColumns = <String, Set<String>>{};
    final allTableNames = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' "
          "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'drift_%'",
        )
        .get();
    for (final t in allTableNames) {
      final tName = t.read<String>('name');
      final cols = await db.customSelect("PRAGMA table_info('$tName')").get();
      existingColumns[tName] = cols.map((c) => c.read<String>('name')).toSet();
    }

    const importOrder = [
      'characters',
      'character_revision_rows',
      'chat_sessions',
      'lorebooks',
      'folders',
      'folder_members',
      'preset_folders',
      'preset_folder_members',
      'character_folders',
      'character_folder_members',
      'lorebook_use_manifests',
      'lorebook_use_manifest_entries',
      'lorebook_use_acceptance_records',
      'character_knowledge_fact_rows',
      'character_session_baseline_rows',
      'reconciliation_successful_runs',
      'ledger_reconciliation_effects',
      'reconciliation_run_invalidations',
      'ledger_reconciliation_checkpoints',
      'ledger_reconciliation_cleanup_journals',
      'card_evolution_collector_runs',
      'card_evolution_observations',
      'ledger_reconciliation_cursors',
      'rewrite_jobs',
      'rewrite_operations',
      'rewrite_operation_revisions',
      'rewrite_evidence_rows',
      'card_evolution_claims',
      'card_evolution_writer_calls',
      'card_evolution_proposal_runs',
      'applied_canon_transition_rows',
      'canon_transition_fact_refs',
      'session_canon_checkpoint_rows',
      'session_lorebook_evolution_rows',
      'session_lorebook_revision_rows',
    ];
    int rank(ArchiveFile file) {
      final table = file.name
          .substring('tables/'.length)
          .replaceAll(RegExp(r'\.jsonl$'), '');
      final index = importOrder.indexOf(table);
      return index < 0 ? importOrder.length : index;
    }

    tableFiles.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.name.compareTo(b.name);
    });

    final localSecrets = keysStripped
        ? await _readLocalTableSecrets()
        : const <String, List<Map<String, Object?>>>{};

    onProgress?.call('Importing tables...');
    await db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      if (schemaVersion < 12) {
        await _clearAgentOpsStateMissingFromLegacyBackup();
      }
      for (final f in tableFiles) {
        _cancel.check();
        // e.g. tables/characters.jsonl → characters
        final tableName = f.name
            .substring('tables/'.length)
            .replaceAll(RegExp(r'\.jsonl$'), '');
        final knownCols = existingColumns[tableName];
        if (knownCols == null) continue;
        onProgress?.call('Importing $tableName...');
        await _importTableFromJsonl(f, tableName, knownCols);
        // Truncate WAL between tables to keep heap small.
        await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      }
      if (schemaVersion < 13) {
        await _clearLegacyCollectorCadence();
      }
      await _refillTableSecrets(localSecrets);
      await db.applyLegacyStudioRuntimePayloads(_legacyStudioRuntimeRows);
      if (schemaVersion >= 11) await _rebuildSessionLorebookEmbeddingQueue();
    } finally {
      await db.customStatement('PRAGMA foreign_keys = ON');
    }

    onProgress?.call('Restoring avatars...');
    _cancel.check();
    await _restoreAvatarsFromZip(avatarFiles);

    onProgress?.call('Restoring gallery...');
    _cancel.check();
    await _restoreGalleryFromZip(galleryFiles);

    if (hasPlugins) {
      onProgress?.call('Restoring plugins...');
      _cancel.check();
      await _restorePlugins(archive);
    }

    onProgress?.call('Restoring settings...');
    await _restorePreferences(archive, keysStripped: keysStripped);
  }

  /// Replaces the installed plugins with the archive's. Permissions stay
  /// with this device (see `PluginPermissionSettler`).
  Future<void> _restorePlugins(Archive archive) async {
    final snapshot = PluginSnapshot(
      PluginStore.inAppData(imageStorage.baseDir),
    );
    await snapshot.restoreBackup(() async {
      for (final f in archive.files) {
        if (!f.isFile) continue;
        final target = snapshot.backupTarget(f.name);
        if (target == null) continue;
        final bytes = f.readBytes();
        f.clear();
        if (bytes == null) continue;
        final file = File(target);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
      }
    });
  }

  /// The device's credentials, keyed by table, captured before a keyless
  /// backup replaces the tables that hold them.
  Future<Map<String, List<Map<String, Object?>>>>
  _readLocalTableSecrets() async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final entry in BackupSecrets.tableColumns.entries) {
      final rows = await db
          .customSelect(
            'SELECT config_id, ${entry.value.join(', ')} '
            'FROM ${entry.key}',
          )
          .get();
      out[entry.key] = rows.map((r) => r.data).toList();
    }
    return out;
  }

  /// Puts the device's credentials back into restored rows the backup left
  /// without them. Rows are matched by `config_id`; a key the backup does
  /// carry is never overwritten.
  Future<void> _refillTableSecrets(
    Map<String, List<Map<String, Object?>>> local,
  ) async {
    for (final entry in local.entries) {
      for (final row in entry.value) {
        for (final column in BackupSecrets.tableColumns[entry.key]!) {
          final value = row[column];
          if (value is! String || value.isEmpty) continue;
          await db.customStatement(
            'UPDATE ${entry.key} SET $column = ? '
            "WHERE config_id = ? AND ($column IS NULL OR $column = '')",
            [value, row['config_id']],
          );
        }
      }
    }
  }

  Future<void> _clearAgentOpsStateMissingFromLegacyBackup() =>
      db.transaction(() async {
        for (final table in const [
          'card_evolution_writer_calls',
          'card_evolution_claims',
          'card_evolution_observations',
          'card_evolution_collector_runs',
          'ledger_reconciliation_cursors',
          'ledger_reconciliation_cleanup_journals',
          'ledger_reconciliation_checkpoints',
          'ledger_reconciliation_effects',
          'reconciliation_run_invalidations',
          'reconciliation_successful_runs',
          'lorebook_use_acceptance_records',
          'lorebook_use_manifest_entries',
          'lorebook_use_manifests',
        ]) {
          await db.customStatement('DELETE FROM $table');
        }
      });

  Future<void> _clearLegacyCollectorCadence() => db.transaction(() async {
    await db.customStatement(
      'DELETE FROM card_evolution_writer_calls WHERE claim_id IN '
      "(SELECT id FROM card_evolution_claims WHERE status <> 'completed')",
    );
    await db.customStatement(
      "DELETE FROM card_evolution_claims WHERE status <> 'completed'",
    );
    await db.customStatement('DELETE FROM card_evolution_collector_runs');
    await db.customStatement('DELETE FROM card_evolution_observations');
  });

  /// Restores all SharedPreferences from [preferences.json] inside the ZIP.
  /// Keys are written as-is; missing file is silently ignored (v1 legacy or
  /// older backups that pre-date the preferences export).
  ///
  /// With [keysStripped] the archive's blanked secret fields inside JSON
  /// preferences are filled from the values already on the device.
  Future<void> _restorePreferences(
    Archive archive, {
    bool keysStripped = false,
  }) async {
    final matches = archive.files
        .where((f) => f.isFile && f.name == 'preferences.json')
        .toList();
    if (matches.isEmpty) return;

    final preferencesEntry = matches.first;
    final bytes = preferencesEntry.readBytes();
    preferencesEntry.clear();
    if (bytes == null || bytes.isEmpty) return;

    Map<String, dynamic> map;
    try {
      map = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    for (final entry in map.entries) {
      final key = entry.key;
      final value = keysStripped
          ? BackupSecrets.refillPref(entry.value, prefs.get(key))
          : entry.value;
      try {
        if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is String) {
          await prefs.setString(key, value);
        } else if (value is List) {
          await prefs.setStringList(
            key,
            value.map((e) => e.toString()).toList(),
          );
        }
      } catch (_) {
        // Skip individual keys that fail (e.g. type mismatch from older schema).
      }
    }
  }

  /// Imports one `tables/<name>.jsonl` entry, row by row.
  ///
  /// The old path read the whole entry into memory, decoded it into one string,
  /// split that into a list of every line, and then queued every INSERT into a
  /// single batch (plus a second copy in a buffer that was never read) — four
  /// simultaneous copies of a table that runs to hundreds of megabytes in a
  /// chat-heavy library, which is where a restore ran out of memory. Lines are
  /// now streamed and written [_batchSize] at a time, so peak memory is one
  /// chunk plus one batch no matter how big the table is.
  Future<void> _importTableFromJsonl(
    ArchiveFile file,
    String tableName,
    Set<String> knownCols,
  ) async {
    try {
      await db.customStatement('DELETE FROM $tableName');
    } catch (_) {}

    // This table is inserted in a specific order (variation rows first), so its
    // lines have to be buffered before anything can be written. It holds one
    // row per acceptance — nothing like the tables the streaming path exists
    // for.
    if (tableName == 'lorebook_use_acceptance_records') {
      final lines = <String>[];
      await for (final line in _tableLines(file)) {
        lines.add(line);
      }
      lines.sort((a, b) => _acceptanceRank(a).compareTo(_acceptanceRank(b)));
      var pending = <String>[];
      for (final line in lines) {
        pending.add(line);
        if (pending.length >= _batchSize) {
          _cancel.check();
          await _insertJsonlRows(tableName, knownCols, pending);
          pending = <String>[];
        }
      }
      await _insertJsonlRows(tableName, knownCols, pending);
      return;
    }

    var pending = <String>[];
    await for (final line in _tableLines(file)) {
      pending.add(line);
      if (pending.length >= _batchSize) {
        _cancel.check();
        await _insertJsonlRows(tableName, knownCols, pending);
        pending = <String>[];
      }
    }
    await _insertJsonlRows(tableName, knownCols, pending);
  }

  /// Streams the non-empty lines of a `.jsonl` archive entry.
  ///
  /// Entries past [_spillToDiskBytes] are decompressed straight to a temp file
  /// and read back from there: `ArchiveFile` can only hand out its content as
  /// one decompressed buffer it then caches, which for the chat tables is the
  /// allocation that kills the import. Smaller entries take the in-memory path
  /// and are released right after.
  Stream<String> _tableLines(ArchiveFile file) async* {
    final spill = _spillToDisk(file);
    if (spill != null) {
      try {
        yield* spill
            .openRead()
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .where((line) => line.trim().isNotEmpty);
      } finally {
        try {
          if (spill.existsSync()) spill.deleteSync();
        } catch (_) {}
      }
      return;
    }

    try {
      yield* readArchiveFileLines(file).where((l) => l.trim().isNotEmpty);
    } finally {
      // ArchiveFile caches what it decompressed; drop it before the next table.
      file.clear();
    }
  }

  /// Decompresses [file] straight to a temp file when it is too big to hold in
  /// memory, and returns that file.
  ///
  /// Returns null when the entry is small enough to read in memory, or when the
  /// spill could not be written (no temp space, read-only tmp) — the caller
  /// then falls back to the in-memory read, because a hungrier import still
  /// beats a failed restore.
  File? _spillToDisk(ArchiveFile file) {
    if (file.size <= _spillToDiskBytes) return null;

    final spill = File(
      p.join(
        Directory.systemTemp.path,
        'glaze_restore_${DateTime.now().microsecondsSinceEpoch}_'
        '${p.basename(file.name)}',
      ),
    );
    try {
      final sink = OutputFileStream(spill.path);
      try {
        // Streams the inflate straight into the file: nothing but the codec's
        // own window is held in memory.
        file.decompress(sink);
      } finally {
        sink.closeSync();
      }
      file.clear();
      return spill;
    } catch (_) {
      try {
        if (spill.existsSync()) spill.deleteSync();
      } catch (_) {}
      return null;
    }
  }

  static int _acceptanceRank(String line) {
    try {
      final row = jsonDecode(line) as Map<String, dynamic>;
      return row['acceptance_kind'] == 'variation' ? 0 : 1;
    } catch (_) {
      return 2;
    }
  }

  /// Writes one chunk of JSONL rows in a single batch.
  Future<void> _insertJsonlRows(
    String tableName,
    Set<String> knownCols,
    List<String> lines,
  ) async {
    if (lines.isEmpty) return;
    await db.batch((batch) {
      for (final line in lines) {
        Map<String, dynamic> row;
        try {
          row = jsonDecode(line) as Map<String, dynamic>;
          _stageLegacyStudioRuntimeRow(tableName, row);
          row = _canonicalizeRow(tableName, row);
        } catch (_) {
          continue;
        }
        final statement = _insertStatement(tableName, knownCols, row);
        if (statement == null) continue;
        batch.customStatement(statement.$1, statement.$2);
      }
    });
  }

  /// Builds the INSERT for one decoded row, or null when the row carries no
  /// column this build knows about.
  (String, List<dynamic>)? _insertStatement(
    String tableName,
    Set<String> knownCols,
    Map<String, dynamic> row,
  ) {
    final columns = row.keys.where(knownCols.contains).toList();
    if (columns.isEmpty) return null;

    final placeholders = columns.map((_) => '?').join(', ');
    final quotedColumns = columns.map((c) => '"$c"').join(', ');
    final args = <dynamic>[];
    for (final c in columns) {
      final v = row[c];
      args.add(v is List || v is Map ? jsonEncode(v) : v);
    }
    return (
      'INSERT OR REPLACE INTO $tableName ($quotedColumns) VALUES ($placeholders)',
      args,
    );
  }

  Future<void> _rebuildSessionLorebookEmbeddingQueue() async {
    await db.transaction(() async {
      await db.customStatement(
        "DELETE FROM embeddings WHERE source_type = 'session_lorebook_entry'",
      );
      await db.delete(db.sessionLorebookEmbeddingJobRows).go();
      final overlays = await db.select(db.sessionLorebookEvolutionRows).get();
      final jobs = SessionLorebookEmbeddingJobRepo(db);
      for (final overlay in overlays) {
        final checkpoint =
            await (db.select(db.sessionCanonCheckpointRows)
                  ..where(
                    (row) => row.chatSessionId.equals(overlay.chatSessionId),
                  )
                  ..orderBy([(row) => OrderingTerm.desc(row.sequence)])
                  ..limit(1))
                .getSingleOrNull();
        if (checkpoint == null) continue;
        await jobs.enqueueInTransaction(
          sessionId: overlay.chatSessionId,
          checkpointId: checkpoint.id,
          lorebookId: overlay.lorebookId,
          entryId: overlay.entryId,
          expectedContentHash: overlay.contentHash,
        );
      }
    });
  }

  Future<void> _importTablesFromJson(
    Map<String, dynamic> tables, {
    void Function(String stage)? onProgress,
  }) async {
    final existingColumns = <String, Set<String>>{};
    final allTableNames = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type='table' "
          "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'drift_%'",
        )
        .get();
    for (final t in allTableNames) {
      final tName = t.read<String>('name');
      final cols = await db.customSelect("PRAGMA table_info('$tName')").get();
      existingColumns[tName] = cols.map((c) => c.read<String>('name')).toSet();
    }

    await db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      for (final entry in tables.entries) {
        _cancel.check();
        final tableName = entry.key;
        final rows = entry.value as List<dynamic>;
        if (rows.isEmpty) continue;

        onProgress?.call('Importing $tableName...');

        final knownCols = existingColumns[tableName];
        if (knownCols == null) continue;

        try {
          await db.customStatement('DELETE FROM $tableName');
        } catch (_) {}

        await db.transaction(() async {
          await db.batch((batch) {
            var i = 0;
            for (final row in rows) {
              if ((++i % _batchSize) == 0) _cancel.check();
              final source = Map<String, dynamic>.from(row as Map);
              _stageLegacyStudioRuntimeRow(tableName, source);
              final r = _canonicalizeRow(tableName, source);
              final columns = r.keys.where(knownCols.contains).toList();
              if (columns.isEmpty) continue;
              final placeholders = columns.map((_) => '?').join(', ');
              final quotedColumns = columns.map((c) => '"$c"').join(', ');
              final sql =
                  'INSERT OR REPLACE INTO $tableName ($quotedColumns) VALUES ($placeholders)';
              final args = <dynamic>[];
              for (final c in columns) {
                final v = r[c];
                if (v is List || v is Map) {
                  args.add(jsonEncode(v));
                } else {
                  args.add(v);
                }
              }
              batch.customStatement(sql, args);
            }
          });
        });
        await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      }
      await db.applyLegacyStudioRuntimePayloads(_legacyStudioRuntimeRows);
    } finally {
      await db.customStatement('PRAGMA foreign_keys = ON');
    }
  }

  Map<String, dynamic> _canonicalizeRow(
    String tableName,
    Map<String, dynamic> row,
  ) {
    try {
      if (tableName == 'api_configs') {
        bool readBool(String key, {required bool fallback}) {
          final value = row[key];
          if (value is bool) return value;
          if (value is num) return value != 0;
          return fallback;
        }

        return {
          ...row,
          'endpoint': EndpointNormalizer.persistedLlmEndpoint(
            raw: row['endpoint']?.toString() ?? '',
            protocol: row['protocol']?.toString() ?? 'openai',
            model: row['model']?.toString() ?? '',
            stream: readBool('stream', fallback: true),
            useResponsesApi: readBool('use_responses_api', fallback: false),
          ),
          'embedding_endpoint': EndpointNormalizer.persistedEmbeddingEndpoint(
            row['embedding_endpoint']?.toString() ?? '',
          ),
        };
      }
      if (tableName == 'studio_preset_rows') {
        final blocks = row['blocks_json'];
        final source = blocks is String ? blocks : jsonEncode(blocks);
        final canonical = <String, dynamic>{
          ...row,
          'blocks_json': StudioPresetCodec.canonicalizeBlocksJson(source),
        };
        if (row.containsKey('agents_json')) {
          final agents = row['agents_json'];
          final agentsSource = agents is String ? agents : jsonEncode(agents);
          canonical['agents_json'] = StudioAgentCodec.canonicalizeAgentsJson(
            agentsSource,
          );
        }
        return canonical;
      }
      if (tableName == 'studio_config_rows') {
        final agents = row['agents_json'];
        final source = agents is String ? agents : jsonEncode(agents);
        return StudioAgentCodec.canonicalizeConfigRow({
          ...row,
          'agents_json': StudioAgentCodec.canonicalizeAgentsJson(source),
        });
      }
    } on Object {
      return row;
    }
    return row;
  }

  void _stageLegacyStudioRuntimeRow(
    String tableName,
    Map<String, dynamic> row,
  ) {
    if (tableName != 'studio_config_rows') return;
    const executionKeys = {
      'agents_json',
      'agents',
      'run_api_config_id',
      'runApiConfigId',
      'expensive_api_config_id',
      'expensiveApiConfigId',
      'cheap_api_config_id',
      'cheapApiConfigId',
      'cleaner_api_config_id',
      'cleanerApiConfigId',
      'max_final_history_messages',
      'maxFinalHistoryMessages',
    };
    if (row.keys.any(executionKeys.contains)) {
      _legacyStudioRuntimeRows.add(Map<String, dynamic>.from(row));
    }
  }

  Future<void> restoreGalleryImages(Map<String, dynamic>? galleryData) async {
    if (galleryData == null) return;

    for (final entry in galleryData.entries) {
      final charId = entry.key;
      final images = entry.value as List<dynamic>;

      final restoredEntries = <Map<String, dynamic>>[];

      for (final img in images) {
        _cancel.check();
        final imgMap = img as Map<String, dynamic>;
        final entryData = imgMap['entry'] as Map<String, dynamic>?;
        final base64Data = imgMap['base64'] as String?;
        if (base64Data == null) continue;

        final ext = extFromEntry(entryData);
        final id =
            entryData?['id'] as String? ??
            'gal_${DateTime.now().millisecondsSinceEpoch}';

        try {
          final savedPath = await imageStorage.saveBytes(
            base64Decode(base64Data),
            'gallery/$charId',
            id,
            ext,
          );
          if (entryData != null) {
            restoredEntries.add({...entryData, 'imagePath': savedPath});
          }
        } catch (_) {}
      }

      if (restoredEntries.isNotEmpty) {
        try {
          await db.customStatement(
            'UPDATE characters SET gallery_json = ? WHERE char_id = ?',
            [jsonEncode(restoredEntries), charId],
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _restoreAvatars(Map<String, dynamic>? avatarsData) async {
    if (avatarsData == null) return;

    final chars = avatarsData['characters'] as Map<String, dynamic>?;
    if (chars != null) {
      for (final e in chars.entries) {
        _cancel.check();
        if (e.value is! String) continue;
        try {
          final bytes = base64Decode(e.value as String);
          final savedPath = await imageStorage.saveAvatar(
            e.key,
            Uint8List.fromList(bytes),
          );
          await db.customStatement(
            'UPDATE characters SET avatar_path = ? WHERE char_id = ?',
            [savedPath, e.key],
          );
        } catch (_) {}
      }
    }

    final personas = avatarsData['personas'] as Map<String, dynamic>?;
    if (personas != null) {
      for (final e in personas.entries) {
        _cancel.check();
        if (e.value is! String) continue;
        try {
          final bytes = base64Decode(e.value as String);
          final savedPath = await imageStorage.saveAvatar(
            e.key,
            Uint8List.fromList(bytes),
          );
          await db.customStatement(
            'UPDATE personas SET avatar_path = ? WHERE persona_id = ?',
            [savedPath, e.key],
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _restoreAvatarsFromZip(List<ArchiveFile> avatarFiles) async {
    for (final f in avatarFiles) {
      _cancel.check();
      // avatars/<id>.png → id
      final base = p.basenameWithoutExtension(f.name);
      if (base.isEmpty) continue;
      try {
        final bytes = f.readBytes();
        f.clear();
        if (bytes == null) continue;
        final savedPath = await imageStorage.saveAvatar(base, bytes);
        if (f.name.startsWith('avatars/characters/') || !f.name.contains('/')) {
          await db.customStatement(
            'UPDATE characters SET avatar_path = ? WHERE char_id = ?',
            [savedPath, base],
          );
        } else if (f.name.startsWith('avatars/personas/')) {
          await db.customStatement(
            'UPDATE personas SET avatar_path = ? WHERE persona_id = ?',
            [savedPath, base],
          );
        }
      } catch (_) {}
    }
  }

  Future<void> _restoreGalleryFromZip(List<ArchiveFile> galleryFiles) async {
    // group by charId (gallery/<charId>/<id>.<ext>)
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final f in galleryFiles) {
      _cancel.check();
      final rel = f.name.substring('gallery/'.length);
      final parts = rel.split('/');
      if (parts.length < 2) continue;
      final charId = parts.first;
      final filename = parts.last;
      final ext = p.extension(filename).replaceFirst('.', '');
      final id = p.basenameWithoutExtension(filename);
      try {
        final bytes = f.readBytes();
        f.clear();
        if (bytes == null) continue;
        final savedPath = await imageStorage.saveBytes(
          bytes,
          'gallery/$charId',
          id,
          ext.isEmpty ? 'png' : ext,
        );
        grouped.putIfAbsent(charId, () => []).add({
          'id': id,
          'characterId': charId,
          'imagePath': savedPath,
        });
      } catch (_) {}
    }
    for (final e in grouped.entries) {
      try {
        await db.customStatement(
          'UPDATE characters SET gallery_json = ? WHERE char_id = ?',
          [jsonEncode(e.value), e.key],
        );
      } catch (_) {}
    }
  }
}
