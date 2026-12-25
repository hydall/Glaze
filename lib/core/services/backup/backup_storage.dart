import 'dart:io';

import 'package:path/path.dart' as p;
// Pinned via dependency_overrides to keep Windows builds green; see docs/BUILD_NOTES.md.
// ignore: depend_on_referenced_packages
import 'package:path_provider/path_provider.dart';

/// Whether [error] means the device ran out of storage, whether a file write
/// or SQLite hit it.
bool isOutOfSpace(Object error) {
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    // ERROR_DISK_FULL and ERROR_HANDLE_DISK_FULL; ENOSPC elsewhere.
    if (Platform.isWindows ? code == 112 || code == 39 : code == 28) {
      return true;
    }
  }
  final text = describeBackupError(error);
  return text.contains('database or disk is full') ||
      text.contains('No space left on device');
}

/// The first line of [error], shortened. An SQLite error goes on to print the
/// statement with its parameters, which in a restore are the user's chats:
/// that part must not reach the log.
String describeBackupError(Object error) {
  final line = error.toString().split('\n').first;
  return line.length > 300 ? '${line.substring(0, 300)}…' : line;
}

/// Cleans up the full-size copies a backup leaves in the app's temp folders.
///
/// On mobile the file picker hands over a copy of the chosen file, not the
/// file itself, and never deletes it. An import or export the system killed
/// leaves its own files too. For a backup of several gigabytes, each failed
/// attempt made the next one more likely to run out of storage.
///
/// Does nothing on desktop, where the picked path is the user's own file and
/// the temp folder is shared with other running copies of the app.
abstract final class BackupTempFiles {
  /// Deletes what earlier imports and exports left behind. Call only while no
  /// import or export is running.
  static Future<void> sweep() async {
    for (final dir in await _appTempDirs()) {
      await sweepIn(dir);
    }
  }

  /// Deletes the picker's copy at [path]; leaves any file outside the app's
  /// temp folders alone.
  static Future<void> discardPicked(String path) async =>
      discardPickedIn(path, await _appTempDirs());

  static Future<void> sweepIn(Directory dir) async {
    for (final entry in await _list(dir)) {
      final name = p.basename(entry.path);
      if (name.startsWith('glaze_restore_') ||
          name.startsWith('glaze_backup_staging_') ||
          _isBackupFile(entry)) {
        await _delete(entry);
      } else if (name == 'file_picker' && entry is Directory) {
        // Android: file_picker/<timestamp>/<name>. Other pickers in the app
        // share this folder, so only backups go.
        for (final pick in await _list(entry)) {
          if (pick is! Directory) continue;
          for (final file in await _list(pick)) {
            if (_isBackupFile(file)) await _delete(file);
          }
        }
      }
    }
  }

  static Future<void> discardPickedIn(
    String path,
    Iterable<Directory> tempDirs,
  ) async {
    if (tempDirs.any((dir) => p.isWithin(dir.path, path))) {
      await _delete(File(path));
    }
  }

  static bool _isBackupFile(FileSystemEntity entry) =>
      entry is File &&
      const {'.glz', '.tbk'}.contains(p.extension(entry.path).toLowerCase());

  static Future<List<Directory>> _appTempDirs() async {
    if (!Platform.isAndroid && !Platform.isIOS) return const [];
    final dirs = {Directory.systemTemp.path};
    try {
      dirs.add((await getTemporaryDirectory()).path);
    } catch (_) {}
    return dirs.map(Directory.new).toList();
  }

  static Future<List<FileSystemEntity>> _list(Directory dir) async {
    try {
      return await dir.list(followLinks: false).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _delete(FileSystemEntity entry) async {
    try {
      await entry.delete(recursive: true);
    } catch (_) {}
  }
}
