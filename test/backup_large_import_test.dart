import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/services/backup/backup_storage.dart';
import 'package:glaze_flutter/core/services/backup/backup_table_reader.dart';
import 'package:glaze_flutter/core/services/backup_service.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('glaze_large_import_');
  });

  // Not wrapped: on Windows this fails when an import leaves the file open.
  tearDown(() => dir.deleteSync(recursive: true));

  File writeZip(Map<String, String> entries, CompressionType compression) {
    final archive = Archive();
    for (final e in entries.entries) {
      archive.addFile(
        ArchiveFile.bytes(e.key, utf8.encode(e.value))
          ..compression = compression,
      );
    }
    return File(p.join(dir.path, 'backup.glz'))
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }

  Set<String> spills() => Directory.systemTemp
      .listSync()
      .map((e) => p.basename(e.path))
      .where((n) => n.startsWith('glaze_restore_'))
      .toSet();

  group('batchLines', () {
    test('bounds a batch by size as well as by row count', () async {
      final bySize = await batchLines(
        Stream.fromIterable(['aaaa', 'bbbb', 'cccc']),
        maxChars: 8,
      ).toList();
      expect(bySize, [
        ['aaaa', 'bbbb'],
        ['cccc'],
      ]);

      final byRows = await batchLines(
        Stream.fromIterable(['a', 'b', 'c']),
        maxRows: 2,
      ).toList();
      expect(byRows, [
        ['a', 'b'],
        ['c'],
      ]);
    });

    test('a line over the limit goes alone and nothing is lost', () async {
      final batches = await batchLines(
        Stream.fromIterable(['a', 'x' * 50, 'b']),
        maxChars: 10,
      ).toList();
      expect(batches, [
        ['a'],
        ['x' * 50],
        ['b'],
      ]);
      expect(await batchLines(const Stream.empty()).toList(), isEmpty);
    });
  });

  group('openTableLines', () {
    // Over the 8 MB limit; Cyrillic so characters straddle chunk boundaries.
    final lines = List.generate(60, (i) => '$i ${'ж' * 80000}');

    for (final (compression, spilled) in [
      (CompressionType.none, false),
      (CompressionType.deflate, true),
    ]) {
      test('reads a big ${compression.name} entry', () async {
        final before = spills();
        final zip = writeZip({
          'tables/x.jsonl': '${lines.join('\n')}\n',
        }, compression);
        final input = InputFileStream(zip.path);
        final entry = ZipDecoder().decodeStream(input).files.single;

        final opened = openTableLines(entry);
        expect(spills().difference(before), hasLength(spilled ? 1 : 0));
        expect(await opened.toList(), lines);
        expect(spills().difference(before), isEmpty);
        await input.close();
      });
    }
  });

  test('a restore keeps every chat and lets go of the backup file', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final messages = jsonEncode([
      {'content': 'ж' * 400000},
    ]);
    final zip = writeZip({
      'manifest.json': jsonEncode({'schemaVersion': 14}),
      'tables/chat_sessions.jsonl': [
        for (var i = 0; i < 25; i++)
          jsonEncode({
            'session_id': 's$i',
            'character_id': 'c',
            'session_index': i,
            'messages_json': messages,
          }),
      ].join('\n'),
    }, CompressionType.none);

    await BackupService(
      db,
      ImageStorageService(p.join(dir.path, 'images')),
    ).importBackupFromFile(zip.path);

    final rows = await db.select(db.chatSessions).get();
    expect(rows, hasLength(25));
    expect(rows.every((r) => r.messagesJson == messages), isTrue);
    zip.deleteSync();
  });

  group('storage errors', () {
    test('recognises a full disk from a file write and from SQLite', () {
      final code = Platform.isWindows ? 112 : 28;
      expect(
        isOutOfSpace(FileSystemException('w', 'f', OSError('', code))),
        isTrue,
      );
      expect(
        isOutOfSpace(
          Exception('SqliteException(13): database or disk is full (code 13)'),
        ),
        isTrue,
      );
      expect(isOutOfSpace(const FormatException('bad')), isFalse);
      expect(
        isOutOfSpace(const FileSystemException('w', 'f', OSError('', 2))),
        isFalse,
      );
    });

    test('never carries statement parameters into the log', () {
      final text = describeBackupError(
        Exception('SqliteException(1): oops\n  parameters: private chat'),
      );
      expect(text, contains('oops'));
      expect(text, isNot(contains('private chat')));
    });
  });

  group('BackupTempFiles', () {
    File make(String relative) =>
        File(p.join(dir.path, relative))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');

    test('sweeps leftover backups and nothing else', () async {
      final gone = [
        make('glaze_restore_1_chat_sessions.jsonl'),
        make('glaze_backup_staging_a/presets.jsonl'),
        make('Glaze_backup_2026.glz'),
        make('file_picker/123/old.GLZ'),
        make('file_picker/124/old.tbk'),
      ];
      final kept = [make('file_picker/125/photo.png'), make('other/a.txt')];

      await BackupTempFiles.sweepIn(dir);

      expect(gone.where((f) => f.existsSync()), isEmpty);
      expect(kept.every((f) => f.existsSync()), isTrue);
    });

    test('discards a picked copy only inside the temp folder', () async {
      final copy = make('cache/file_picker/1/backup.zip');
      final original = make('downloads/backup.zip');
      final temp = [Directory(p.join(dir.path, 'cache'))];

      await BackupTempFiles.discardPickedIn(copy.path, temp);
      await BackupTempFiles.discardPickedIn(original.path, temp);

      expect(copy.existsSync(), isFalse);
      expect(original.existsSync(), isTrue);
    });
  });
}
