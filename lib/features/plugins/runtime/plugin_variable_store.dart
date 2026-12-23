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
/// `{{getglobalvar}}`, as in Tavo.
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
      await _adoptOwnGlobals(pluginId);
      return readSharedVariables({...?await readAppGlobals?.call()});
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
      await _adoptOwnGlobals(pluginId);
      return _serialized(() async {
        // Nothing may be awaited from here to the write: the prompt and the
        // app write these too.
        final stored = <String, dynamic>{...?await readAppGlobals?.call()};
        final root = readSharedVariables(stored);
        change(root);
        _checked(root);
        writeSharedVariables(stored, root);
        await writeAppGlobals?.call(_asText(stored));
        return root;
      });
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

  /// Moves the global variables a Tavo plugin kept in its own file, before
  /// they were shared (or brought by an older data file), to the app's. They
  /// stay in the file when they do not fit.
  Future<void> _adoptOwnGlobals(String pluginId) async {
    final file = globalFile(pluginId);
    if (writeAppGlobals == null || !await file.exists()) return;
    await _serialized(() async {
      final own = await _readFile(file);
      if (own.isEmpty) return;
      final stored = <String, dynamic>{...?await readAppGlobals?.call()};
      adoptOwnVariables(stored, own);
      if (!_fits(readSharedVariables(stored))) return;
      await writeAppGlobals?.call(_asText(stored));
      await file.delete();
    });
  }

  /// The same for the variables it kept in a chat, in [vars].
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
