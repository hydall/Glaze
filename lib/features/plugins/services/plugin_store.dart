import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/installed_plugin.dart';
import '../compat/tavo/tavo_manifest_converter.dart';
import '../models/plugin_manifest.dart';
import '../runtime/plugin_file_store.dart';
import 'plugin_manifest_parser.dart';
import 'plugin_package_reader.dart';

/// On-disk home of installed plugins.
///
/// ```
/// <root>/registry.json          install order, enabled flag, settings
/// <root>/<id>/...               unpacked package (read-only at runtime)
/// <dataRoot>/<id>/...           plugin-owned data (storage shim, files)
/// ```
class PluginStore {
  PluginStore({required this.root, required this.dataRoot});

  /// The store under the app data folder [base].
  factory PluginStore.inAppData(String base) => PluginStore(
    root: p.join(base, 'plugins'),
    dataRoot: p.join(base, 'plugin_data'),
  );

  final String root;
  final String dataRoot;

  File get _registryFile => File(p.join(root, 'registry.json'));

  String packageDir(String id) => p.join(root, id);
  String dataDir(String id) => p.join(dataRoot, id);

  /// The registry as stored: one record per plugin, in install order.
  Future<List<Map<String, dynamic>>> readRecords() => _readRecords();

  /// Replaces the registry with [records].
  Future<void> writeRecords(List<Map<String, Object?>> records) =>
      _writeRecords(records);

  /// The manifest of the package unpacked in [dir].
  Future<PluginManifest> readManifest(String dir) => _readManifest(dir);

  Future<List<Map<String, dynamic>>> _readRecords() async {
    final file = _registryFile;
    if (!await file.exists()) return [];
    try {
      final json = jsonDecode(await file.readAsString());
      final list = json is Map ? json['plugins'] : null;
      if (list is! List) return [];
      return [
        for (final r in list)
          if (r is Map && r['id'] is String) Map<String, dynamic>.from(r),
      ];
    } catch (e) {
      debugPrint('[PluginStore] registry unreadable: $e');
      return [];
    }
  }

  Future<void> _writeRecords(List<Map<String, Object?>> records) async {
    await Directory(root).create(recursive: true);
    final tmp = File('${_registryFile.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({'version': 1, 'plugins': records}),
      flush: true,
    );
    await tmp.rename(_registryFile.path);
  }

  /// Every installed plugin whose package still parses, in install order.
  Future<List<InstalledPlugin>> loadAll() async {
    final out = <InstalledPlugin>[];
    final records = await _readRecords();
    var changed = false;
    for (final record in records) {
      final id = record['id'] as String;
      try {
        final found = <String>{};
        final before = jsonEncode(record);
        out.add(await _load(id, record, found));
        if (jsonEncode(record) != before) changed = true;
      } catch (e) {
        debugPrint('[PluginStore] skipping $id: $e');
      }
    }
    if (changed) await _writeRecords(records);
    return out;
  }

  /// Permissions its scripts are found to need when read again arrive
  /// switched off, as after an update; they are added to [found] and to the
  /// record, which the caller saves. So do hosts newly found for a plugin
  /// whose internet is on: they would otherwise be reached at once in the
  /// listed-hosts mode, without the user having seen them. Either way the
  /// plugin is marked for the user to look over ([kPluginReviewKey]). A Tavo
  /// plugin allowed its variables before they became the chat's and the app's
  /// has them switched off the same way, once ([kPluginSharedVariablesKey]).
  Future<InstalledPlugin> _load(
    String id,
    Map<String, dynamic> record,
    Set<String> found,
  ) async {
    final dir = packageDir(id);
    final foundHosts = <String>{};
    final manifest = await _readManifest(dir, found, foundHosts);
    final oldRevoked = record['revoked'];
    final networkOff =
        oldRevoked is List && oldRevoked.contains(PluginPermission.network);
    if (foundHosts.isNotEmpty && !networkOff) {
      final old = record['blockedHosts'];
      record['blockedHosts'] = {
        if (old is List) ...old.map((x) => '$x'),
        ...foundHosts,
      }.toList();
    }
    if (manifest.compat == kTavoCompat &&
        record[kPluginSharedVariablesKey] != true) {
      record[kPluginSharedVariablesKey] = true;
      final off =
          oldRevoked is List && oldRevoked.contains(PluginPermission.variables);
      if (manifest.hasPermission(PluginPermission.variables) && !off) {
        found.add(PluginPermission.variables);
      }
    }
    if (found.isNotEmpty) {
      record['revoked'] = {
        if (oldRevoked is List) ...oldRevoked.map((x) => '$x'),
        ...found,
      }.toList();
    }
    if (found.isNotEmpty || foundHosts.isNotEmpty) {
      record[kPluginReviewKey] = true;
    }
    final catalogs = <String, Map<String, String>>{};
    for (final e in manifest.localeFiles.entries) {
      try {
        final json = jsonDecode(
          await File(p.join(dir, e.value)).readAsString(),
        );
        if (json is Map) {
          catalogs[e.key] = {
            for (final m in json.entries)
              if (m.key is String && m.value is String)
                m.key as String: m.value as String,
          };
        }
      } catch (err) {
        debugPrint('[PluginStore] $id catalog ${e.key} unreadable: $err');
      }
    }
    final config = record['config'];
    final grants = record['grants'];
    final revoked = record['revoked'];
    final hosts = record['networkHosts'];
    final blocked = record['blockedHosts'];
    return InstalledPlugin(
      manifest: manifest,
      directory: dir,
      enabled: record['enabled'] == true,
      installedAt: (record['installedAt'] as num?)?.toInt() ?? 0,
      config: config is Map ? Map<String, Object?>.from(config) : const {},
      catalogs: catalogs,
      grants: grants is List
          ? _expandLegacy({for (final g in grants) '$g'}, read: false)
          : const {},
      revoked: revoked is List
          ? _expandLegacy({for (final r in revoked) '$r'}, read: true)
          : const {},
      networkHosts: hosts is List ? {for (final h in hosts) '$h'} : null,
      blockedHosts: blocked is List
          ? {for (final h in blocked) '$h'}
          : const {},
      localNetwork: record['localNetwork'] == true,
      docked: record['dock'] != false,
      hubSlug: record['hub'] is String ? record['hub'] as String : null,
      foundInCode: await _foundInCode(dir, manifest),
      reviewPermissions: record[kPluginReviewKey] == true,
    );
  }

  /// What a converted package uses without its manifest asking for it: its
  /// permissions less those the original manifest converts to.
  Future<Set<String>> _foundInCode(String dir, PluginManifest manifest) async {
    if (manifest.compat != kTavoCompat) return const {};
    try {
      final original = File(p.join(dir, kTavoManifestFile));
      final declared = PluginPermission.expand(
        (convertTavoManifest(
                  jsonDecode(await original.readAsString()),
                )['permissions']
                as List)
            .cast<String>(),
      );
      return {
        for (final x in manifest.permissions)
          if (!declared.contains(x)) x,
      };
    } catch (e) {
      debugPrint('[PluginStore] ${manifest.id} declared permissions: $e');
      return const {};
    }
  }

  /// Grants and revocations saved before `library` and `library.read` were
  /// split up. A grant only matters for permissions that ask, so an old one
  /// stands for those alone.
  static Set<String> _expandLegacy(Set<String> names, {required bool read}) {
    final expanded = PluginPermission.expand(names);
    if (read) return expanded;
    return {
      for (final p in expanded)
        if (names.contains(p) || PluginPermission.asking.contains(p)) p,
    };
  }

  /// Reads `plugin.json`, converting a package installed before it existed.
  /// Permissions a converted package's scripts are newly found to need go
  /// into [found], hosts newly found for one that already had `network`
  /// into [foundHosts].
  Future<PluginManifest> _readManifest(
    String dir, [
    Set<String>? found,
    Set<String>? foundHosts,
  ]) async {
    final own = File(p.join(dir, kPluginManifestFile));
    if (await own.exists()) {
      final json = jsonDecode(await own.readAsString());
      if (json is Map<String, dynamic> && _staleInference(json)) {
        return _reinfer(dir, own, json, found, foundHosts);
      }
      return parsePluginManifest(json);
    }
    final converted = convertTavoManifest(
      jsonDecode(await File(p.join(dir, kTavoManifestFile)).readAsString()),
    );
    await own.writeAsString(jsonEncode(converted));
    return parsePluginManifest(converted);
  }

  static const _legacy = {
    PluginPermission.legacyLibrary,
    PluginPermission.legacyLibraryRead,
    PluginPermission.legacyLibraryCreate,
    PluginPermission.legacyLibraryUpdate,
    PluginPermission.legacyLibraryDelete,
  };

  /// A converted package whose permissions were read off its scripts by an
  /// older [inferTavoPermissions], or before that was done at all.
  static bool _staleInference(Map<String, dynamic> json) =>
      _hasLegacyLibrary(json) ||
      json['compat'] == kTavoCompat &&
          json['permissions'] is List &&
          json[kTavoInferenceKey] != kTavoInferenceVersion;

  static bool _hasLegacyLibrary(Map<String, dynamic> json) {
    final permissions = json['permissions'];
    return json['compat'] == kTavoCompat &&
        permissions is List &&
        permissions.any(_legacy.contains);
  }

  /// Its scripts are read again, once. Library and chat access, including
  /// the old catch-all permission that stood for all of it, is replaced by
  /// what they really use; anything else they need is added, and goes into
  /// [found], and what else it holds stays. Hosts added to a package that
  /// already had `network` go into [foundHosts]; with `network` newly found
  /// they come with it, which starts off.
  Future<PluginManifest> _reinfer(
    String dir,
    File own,
    Map<String, dynamic> json,
    Set<String>? found,
    Set<String>? foundHosts,
  ) async {
    final sources = <String>[];
    await for (final f in Directory(dir).list(recursive: true)) {
      if (f is File &&
          RegExp(r'\.(m?js|html?)$', caseSensitive: false).hasMatch(f.path)) {
        sources.add(await f.readAsString().catchError((_) => ''));
      }
    }
    final scoped = {
      ...PluginPermission.library,
      ...PluginPermission.chats,
      ..._legacy,
    };
    final held = (json['permissions'] as List).cast<String>();
    final inferred = inferTavoPermissions(sources);
    final permissions = {
      for (final x in held)
        if (!scoped.contains(x)) x,
      ...inferred,
    };
    json['permissions'] = permissions.toList();
    if (permissions.contains(PluginPermission.network)) {
      final listed = mergeInferredHosts(json['hosts'], const []);
      final merged = mergeInferredHosts(listed, inferTavoHosts(sources));
      if (held.contains(PluginPermission.network)) {
        foundHosts?.addAll(merged.skip(listed.length).whereType<String>());
      }
      json['hosts'] = merged;
    }
    found?.addAll(
      inferred.where((x) => !scoped.contains(x) && !held.contains(x)),
    );
    json[kTavoInferenceKey] = kTavoInferenceVersion;
    final manifest = parsePluginManifest(json);
    await own.writeAsString(jsonEncode(json));
    return manifest;
  }

  /// Clears every plugin's `files/tmp` (temporary files last one run).
  Future<void> clearTemporaryFiles() async {
    final root = Directory(dataRoot);
    if (!await root.exists()) return;
    await for (final dir in root.list()) {
      if (dir is! Directory) continue;
      final tmp = Directory(p.join(dir.path, 'files', 'tmp'));
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  }

  /// Removes every plugin's files kept for the chat [sessionId].
  Future<void> deleteChatFiles(String sessionId) async {
    final root = Directory(dataRoot);
    if (!await root.exists()) return;
    final segment = PluginFileStore.chatSegment(sessionId);
    await for (final dir in root.list()) {
      if (dir is! Directory) continue;
      final chat = Directory(p.join(dir.path, 'files', 'chat', segment));
      if (await chat.exists()) await chat.delete(recursive: true);
    }
  }

  /// Unpacks [package], replacing an older version of the same plugin and
  /// keeping its settings and enabled state. A package whose author differs
  /// from the installed one's is not trusted as an update: it starts like a
  /// fresh install and the old plugin's data goes. [hubSlug] marks a package
  /// downloaded from the hub; an update from a file keeps the mark.
  Future<InstalledPlugin> install(
    PluginPackage package, {
    String? hubSlug,
  }) async {
    final id = package.manifest.id;
    final staging = Directory(p.join(root, '.staging-$id'));
    if (await staging.exists()) await staging.delete(recursive: true);
    for (final e in package.files.entries) {
      final file = File(p.joinAll([staging.path, ...e.key.split('/')]));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(e.value);
    }
    final target = Directory(packageDir(id));
    final records = await _readRecords();
    var existing = records.where((r) => r['id'] == id).firstOrNull;
    // Permissions the installed version did not ask for start switched off
    // like on a fresh install; the user turns them on.
    PluginManifest? previous;
    if (existing != null && await target.exists()) {
      try {
        previous = await _readManifest(target.path);
      } catch (_) {
        // An unreadable old manifest counts as asking for nothing.
      }
    }
    if (existing != null && !isSamePluginAuthor(previous, package.manifest)) {
      records.remove(existing);
      existing = null;
      previous = null;
      final data = Directory(dataDir(id));
      if (await data.exists()) await data.delete(recursive: true);
    }
    final before = previous?.permissions ?? const <String>[];
    if (await target.exists()) await target.delete(recursive: true);
    await staging.rename(target.path);

    final added = package.manifest.permissions.where(
      (x) => !before.contains(x),
    );
    final oldRevoked = existing?['revoked'];
    final record = <String, Object?>{
      'id': id,
      'enabled': existing == null ? true : existing['enabled'] == true,
      'installedAt': DateTime.now().millisecondsSinceEpoch,
      'config': existing?['config'] ?? const <String, Object?>{},
      'grants': existing?['grants'] ?? const <String>[],
      'revoked': {
        if (oldRevoked is List) ...oldRevoked.map((x) => '$x'),
        ...added,
      }.toList(),
      // The listed-hosts mode with the manifest's hosts on, behind the
      // `network` permission that starts off. An update keeps what the user
      // set up.
      'networkHosts':
          existing != null && !added.contains(PluginPermission.network)
          ? existing['networkHosts']
          : const <String>[],
      'blockedHosts':
          existing != null && !added.contains(PluginPermission.network)
          ? existing['blockedHosts'] ?? const <String>[]
          : const <String>[],
      'localNetwork':
          existing != null && !added.contains(PluginPermission.network)
          ? existing['localNetwork'] == true
          : false,
      if (existing?['dock'] == false) 'dock': false,
      'hub': ?(hubSlug ?? existing?['hub']),
      if (existing == null || existing[kPluginSharedVariablesKey] == true)
        kPluginSharedVariablesKey: true,
    };
    if (existing == null) {
      records.add(record);
    } else {
      records[records.indexOf(existing)] = record;
    }
    await _writeRecords(records);
    return _load(id, record, {});
  }

  Future<void> save(InstalledPlugin plugin) async {
    final records = await _readRecords();
    final index = records.indexWhere((r) => r['id'] == plugin.id);
    if (index < 0) return;
    records[index] = plugin.toRecord();
    await _writeRecords(records);
  }

  Future<void> uninstall(String id) async {
    final records = await _readRecords()
      ..removeWhere((r) => r['id'] == id);
    await _writeRecords(records);
    for (final path in [packageDir(id), dataDir(id)]) {
      final dir = Directory(path);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  /// Packs an installed package back into a zip, as it came in: a converted
  /// package goes without the `plugin.json` Glaze wrote for it.
  Future<Uint8List> exportPackage(String id) async {
    final dir = Directory(packageDir(id));
    final converted = await File(p.join(dir.path, kTavoManifestFile)).exists();
    final archive = Archive();
    final files = await dir
        .list(recursive: true)
        .where((e) => e is File)
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = p.posix.joinAll(
        p.split(p.relative(file.path, from: dir.path)),
      );
      if (converted && name == kPluginManifestFile) continue;
      archive.addFile(ArchiveFile.bytes(name, await file.readAsBytes()));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// Reads a file from an installed package; null when it is missing or the
  /// path is not package-relative.
  Future<Uint8List?> readPackageFile(String id, String path) async {
    if (!isSafePluginPath(path)) return null;
    final file = File(p.joinAll([packageDir(id), ...path.split('/')]));
    return await file.exists() ? file.readAsBytes() : null;
  }
}
