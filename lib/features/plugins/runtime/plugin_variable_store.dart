import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/db/repositories/chat_repo.dart';
import 'plugin_variable_paths.dart';
import 'tavo_shared_variables.dart';

/// Size cap of a plugin's variables in one chat (or its messages), which
/// live in the session row.
const int kPluginVariableMaxBytes = 1024 * 1024;

/// Size cap of the `global` and `shared` files. Converted plugins keep
/// whole databases there, as the app they were written for allows.
const int kPluginGlobalVariableMaxBytes = 16 * 1024 * 1024;

/// Backing store for `glaze.variables.*`. Every plugin has its own
/// variables; `shared` is the one space plugins use together.
///
/// `chat` and `message` live in the session row, so they travel with the
/// chat (`message` is one map keyed by message id); `global` is a JSON file
/// in the plugin's data and `shared` one file for all plugins. All are
/// separate from the ExtBlocks variables.
///
/// Tavo plugins are the exception (see `tavo_shared_variables.dart`): their
/// `chat` scope reaches the store as [tavoChatScope], the chat's own
/// variables, and their `global` one as [tavoGlobalScope], the app's global
/// variables — shared by every Tavo plugin and read by `{{getvar}}` /
/// `{{getglobalvar}}`, as in Tavo. The app keeps those in its preferences and
/// hands them to every prompt build, so they stay under
/// [kPluginVariableMaxBytes] together; a global variable that does not fit is
/// kept in the plugin's own file, where only that plugin sees it.
class PluginVariableStore {
  PluginVariableStore({
    required this.chatRepo,
    required this.globalFile,
    required this.sharedFile,
    this.readAppGlobals,
    this.writeAppGlobals,
  });

  static const tavoChatScope = 'tavoChat';
  static const tavoGlobalScope = 'tavoGlobal';

  /// The app's global variables (`{{getglobalvar}}`), for [tavoGlobalScope].
  final FutureOr<Map<String, String>> Function()? readAppGlobals;
  final FutureOr<void> Function(Map<String, String> vars)? writeAppGlobals;

  static const chatKey = '__plugin_variables';
  static const messageKey = '__plugin_message_variables';

  static String chatKeyFor(String pluginId) => '$chatKey:$pluginId';
  static String messageKeyFor(String pluginId) => '$messageKey:$pluginId';

  final ChatRepo chatRepo;

  /// The `global` file of a plugin.
  final File Function(String pluginId) globalFile;
  final File sharedFile;
  Future<void> _globalLock = Future.value();

  File _fileFor(String pluginId, String scope) =>
      scope == 'shared' ? sharedFile : globalFile(pluginId);

  Future<Map<String, dynamic>> read(
    String pluginId,
    String scope,
    String? sessionId, {
    String? messageId,
  }) async {
    if (scope == tavoGlobalScope) {
      final own = await _serialized(() => _adoptOwnGlobals(pluginId));
      return {
        ...own,
        ...readSharedVariables({...?await readAppGlobals?.call()}),
      };
    }
    if (scope == 'global' || scope == 'shared') {
      return _readFile(_fileFor(pluginId, scope));
    }
    final session = await chatRepo.getById(_requireSession(sessionId));
    if (scope == tavoChatScope) {
      final vars = session?.sessionVars ?? const <String, String>{};
      if (!vars.containsKey(chatKeyFor(pluginId))) {
        return readSharedVariables({...vars});
      }
      return readSharedVariables(
        await chatRepo.updateSessionVarsJson(
          sessionId!,
          (vars) => _adoptOwnChat(pluginId, vars),
        ),
      );
    }
    if (scope == 'message') {
      final all = decodeVariableRoot(
        session?.sessionVars[messageKeyFor(pluginId)],
      );
      final own = all[_requireMessage(messageId)];
      return own is Map ? Map<String, dynamic>.from(own) : {};
    }
    return decodeVariableRoot(session?.sessionVars[chatKeyFor(pluginId)]);
  }

  /// Applies [change] atomically and returns the new root.
  Future<Map<String, dynamic>> update(
    String pluginId,
    String scope,
    String? sessionId,
    void Function(Map<String, dynamic> root) change, {
    String? messageId,
  }) async {
    if (scope == tavoGlobalScope) {
      return _serialized(() => _updateTavoGlobals(pluginId, change));
    }
    if (scope == tavoChatScope) {
      var next = <String, dynamic>{};
      await chatRepo.updateSessionVarsJson(_requireSession(sessionId), (vars) {
        _adoptOwnChat(pluginId, vars);
        next = readSharedVariables(vars);
        change(next);
        _checked(next);
        writeSharedVariables(vars, next);
        return vars;
      });
      return next;
    }
    if (scope == 'global' || scope == 'shared') {
      final file = _fileFor(pluginId, scope);
      return _serialized(() async {
        final root = await _readFile(file);
        change(root);
        await _writeFile(
          file,
          _checked(root, max: kPluginGlobalVariableMaxBytes),
        );
        return root;
      });
    }
    final message = scope == 'message' ? _requireMessage(messageId) : null;
    var next = <String, dynamic>{};
    await chatRepo.updateSessionVarsJson(_requireSession(sessionId), (vars) {
      final key = message == null
          ? chatKeyFor(pluginId)
          : messageKeyFor(pluginId);
      final stored = decodeVariableRoot(vars[key] as String?);
      if (message == null) {
        next = stored;
        change(next);
      } else {
        final own = stored[message];
        next = own is Map ? Map<String, dynamic>.from(own) : {};
        change(next);
        if (next.isEmpty) {
          stored.remove(message);
        } else {
          stored[message] = next;
        }
      }
      final root = message == null ? next : stored;
      final encoded = _checked(root);
      if (root.isEmpty) {
        vars.remove(key);
      } else {
        vars[key] = encoded;
      }
      return vars;
    });
    return next;
  }

  static Map<String, String> _asText(Map<String, dynamic> stored) => {
    for (final e in stored.entries) e.key: '${e.value}',
  };

  /// What a Tavo plugin keeps in its own file because it does not fit into
  /// the app's global variables.
  Future<Map<String, dynamic>> ownTavoGlobals(String pluginId) =>
      _serialized(() => _readOwnGlobals(globalFile(pluginId)));

  Future<Map<String, dynamic>> _readOwnGlobals(File file) async =>
      (await _readFile(file))..removeWhere(
        (k, v) => k.isEmpty || v == null || isAppVariableEntry(k),
      );

  Future<void> _writeOwnGlobals(File file, Map<String, dynamic> own) async {
    if (own.isNotEmpty) {
      await _writeFile(file, _checked(own, max: kPluginGlobalVariableMaxBytes));
    } else if (await file.exists()) {
      await file.delete();
    }
  }

  /// Moves the global variables a Tavo plugin has in its own file (kept there
  /// before they were shared, brought by an older data file, or too big at
  /// the time) to the app's, as far as they fit. Returns those that stay.
  Future<Map<String, dynamic>> _adoptOwnGlobals(String pluginId) async {
    final file = globalFile(pluginId);
    if (writeAppGlobals == null || !await file.exists()) return {};
    final own = await _readOwnGlobals(file);
    if (own.isEmpty) return own;
    final stored = <String, dynamic>{...?await readAppGlobals?.call()};
    final shared = readSharedVariables(stored);
    final stay = {...own}..removeWhere((k, _) => shared.containsKey(k));
    final moved = _takeFitting(shared, stay);
    if (stay.length == own.length) return own;
    if (moved.isNotEmpty) {
      adoptOwnVariables(stored, moved);
      await writeAppGlobals?.call(_asText(stored));
    }
    await _writeOwnGlobals(file, stay);
    return stay;
  }

  Future<Map<String, dynamic>> _updateTavoGlobals(
    String pluginId,
    void Function(Map<String, dynamic> root) change,
  ) async {
    final file = globalFile(pluginId);
    final own = await _adoptOwnGlobals(pluginId);
    var stored = <String, dynamic>{...?await readAppGlobals?.call()};
    final shared = readSharedVariables(stored);
    final root = {...own, ...shared};
    final before = {for (final e in root.entries) e.key: jsonEncode(e.value)};
    change(root);
    root.removeWhere((_, value) => value == null);
    final changed = {
      for (final e in root.entries)
        if (before[e.key] != jsonEncode(e.value)) e.key: e.value,
    };
    checkSharedVariableNames(changed.keys);

    bool untouched(String name) =>
        root.containsKey(name) && !changed.containsKey(name);
    final tooBig = {...changed};
    final fitting = _takeFitting({
      for (final e in shared.entries)
        if (untouched(e.key)) e.key: e.value,
    }, tooBig);
    if (tooBig.isNotEmpty) {
      // Before they leave the app's variables, so that a failed write loses
      // nothing.
      await _writeOwnGlobals(file, {
        for (final e in own.entries)
          if (root.containsKey(e.key)) e.key: e.value,
        ...tooBig,
      });
      stored = {...?await readAppGlobals?.call()};
    }
    // Nothing may be awaited from the last read of the app's variables to
    // here: the prompt and the app write these too.
    final next = readSharedVariables(stored)
      ..removeWhere(
        (name, _) =>
            tooBig.containsKey(name) ||
            (shared.containsKey(name) && !root.containsKey(name)),
      )
      ..addAll(fitting);
    writeSharedVariables(stored, next);
    await writeAppGlobals?.call(_asText(stored));
    if (own.keys.any((name) => !untouched(name))) {
      await _writeOwnGlobals(file, {
        for (final e in own.entries)
          if (untouched(e.key)) e.key: e.value,
        ...tooBig,
      });
    }
    return root;
  }

  /// Takes out of [candidates] the variables that fit next to [shared],
  /// smallest first, and returns them.
  static Map<String, dynamic> _takeFitting(
    Map<String, dynamic> shared,
    Map<String, dynamic> candidates,
  ) {
    int bytes(Object? value) => utf8.encode(jsonEncode(value)).length;
    // An entry is counted with its braces, which covers its comma.
    final sizes = {
      for (final e in candidates.entries) e.key: bytes({e.key: e.value}),
    };
    var used = bytes(shared);
    final fitting = <String, dynamic>{};
    for (final name
        in sizes.keys.toList()
          ..sort((a, b) => sizes[a]!.compareTo(sizes[b]!))) {
      if (used + sizes[name]! > kPluginVariableMaxBytes) break;
      used += sizes[name]!;
      fitting[name] = candidates.remove(name);
    }
    return fitting;
  }

  /// Moves the variables a Tavo plugin kept to itself in a chat, before they
  /// were shared, to the chat's own, in [vars]. They stay when they do not fit.
  Map<String, dynamic> _adoptOwnChat(
    String pluginId,
    Map<String, dynamic> vars,
  ) {
    final key = chatKeyFor(pluginId);
    final own = decodeVariableRoot(vars[key] as String?);
    if (own.isEmpty) return vars;
    final merged = {...vars}..remove(key);
    adoptOwnVariables(merged, own);
    if (!_fits(readSharedVariables(merged))) return vars;
    return vars
      ..clear()
      ..addAll(merged);
  }

  static bool _fits(Map<String, dynamic> root) =>
      utf8.encode(jsonEncode(root)).length <= kPluginVariableMaxBytes;

  /// Drops what [pluginId] kept in chats, for an uninstall or a package from
  /// another author taking over its id. Its `global` file goes with its
  /// data folder.
  Future<void> forgetPlugin(String pluginId) async {
    final keys = {chatKeyFor(pluginId), messageKeyFor(pluginId)};
    final ids = {
      for (final key in keys)
        ...await chatRepo.sessionIdsWithVarsContaining(jsonEncode(key)),
    };
    for (final id in ids) {
      await chatRepo.updateSessionVarsJson(
        id,
        (vars) => vars..removeWhere((k, _) => keys.contains(k)),
      );
    }
  }

  /// What [pluginId] keeps in every chat, by session id: `chat` is its chat
  /// variables and `messages` its message variables by message id.
  Future<Map<String, Map<String, dynamic>>> readChats(String pluginId) async {
    final keys = {
      'chat': chatKeyFor(pluginId),
      'messages': messageKeyFor(pluginId),
    };
    final ids = {
      for (final key in keys.values)
        ...await chatRepo.sessionIdsWithVarsContaining(jsonEncode(key)),
    };
    final out = <String, Map<String, dynamic>>{};
    for (final id in ids.toList()..sort()) {
      final vars = (await chatRepo.getById(id))?.sessionVars ?? const {};
      final entry = <String, dynamic>{
        for (final e in keys.entries)
          if (decodeVariableRoot(vars[e.value]) case final root
              when root.isNotEmpty)
            e.key: root,
      };
      if (entry.isNotEmpty) out[id] = entry;
    }
    return out;
  }

  /// Replaces what [pluginId] keeps in chats with [chats], shaped as
  /// [readChats] returns it. Chats this device does not have are skipped;
  /// returns how many were.
  Future<int> replaceChats(
    String pluginId,
    Map<String, Map<String, dynamic>> chats,
  ) async {
    await forgetPlugin(pluginId);
    final keys = {
      'chat': chatKeyFor(pluginId),
      'messages': messageKeyFor(pluginId),
    };
    var skipped = 0;
    for (final e in chats.entries) {
      if (await chatRepo.getById(e.key) == null) {
        skipped++;
        continue;
      }
      final encoded = {
        for (final k in keys.entries)
          if (e.value[k.key] case final Map<dynamic, dynamic> root
              when root.isNotEmpty)
            k.value: _checked(Map<String, dynamic>.from(root)),
      };
      if (encoded.isEmpty) continue;
      await chatRepo.updateSessionVarsJson(
        e.key,
        (vars) => vars..addAll(encoded),
      );
    }
    return skipped;
  }

  /// Drops the message-scope variables of deleted messages.
  Future<void> forgetMessages(String sessionId, Set<String> messageIds) async {
    if (messageIds.isEmpty) return;
    await chatRepo.updateSessionVarsJson(sessionId, (vars) {
      final keys = [
        for (final k in vars.keys)
          if (k.startsWith('$messageKey:')) k,
      ];
      for (final key in keys) {
        final stored = decodeVariableRoot(vars[key] as String?);
        final before = stored.length;
        stored.removeWhere((id, _) => messageIds.contains(id));
        if (stored.length == before) continue;
        if (stored.isEmpty) {
          vars.remove(key);
        } else {
          vars[key] = jsonEncode(stored);
        }
      }
      return vars;
    });
  }

  String _requireSession(String? sessionId) {
    if (sessionId == null || sessionId.isEmpty) {
      throw StateError('No chat is open');
    }
    return sessionId;
  }

  String _requireMessage(String? messageId) {
    if (messageId == null || messageId.isEmpty) {
      throw ArgumentError('Message variables need a message id');
    }
    return messageId;
  }

  String _checked(
    Map<String, dynamic> root, {
    int max = kPluginVariableMaxBytes,
  }) {
    final encoded = jsonEncode(root);
    if (utf8.encode(encoded).length > max) {
      throw StateError('Plugin variables exceed $max bytes');
    }
    return encoded;
  }

  Future<Map<String, dynamic>> _readFile(File file) async {
    if (!await file.exists()) return {};
    return decodeVariableRoot(await file.readAsString());
  }

  Future<void> _writeFile(File file, String encoded) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(encoded, flush: true);
    await tmp.rename(file.path);
  }

  Future<T> _serialized<T>(Future<T> Function() op) {
    final run = _globalLock.then((_) => op());
    _globalLock = run.then((_) {}, onError: (_) {});
    return run;
  }
}
