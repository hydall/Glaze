import '../../models/plugin_manifest.dart';
import '../plugin_api.dart';
import '../plugin_variable_paths.dart';
import '../tavo_shared_variables.dart';

/// `glaze.variables.*`: `list(scope)`, `get(name, scope)`, `set(name, value,
/// scope)`, `update(name, value, scope)` (shallow merge), `delete(name, scope)`.
/// Scope is `'chat'` (default), `'global'`, `{ scope: 'message', id }` or
/// `'shared'`. Each plugin has its own variables; `shared` is the space all
/// plugins read and write together. The plugin's own variables need
/// `variables`, the shared ones `variables.shared`. A Tavo plugin's `chat`
/// and `global` are the chat's and the app's variables, as in Tavo (see
/// `tavo_shared_variables.dart`).
Map<String, PluginMethod> variablesApi() => {
  'variables.list': const PluginMethod(_list, exposedBy: _p),
  'variables.get': const PluginMethod(_get, exposedBy: _p),
  'variables.set': const PluginMethod(_set, exposedBy: _p),
  'variables.update': const PluginMethod(_update, exposedBy: _p),
  'variables.delete': const PluginMethod(_delete, exposedBy: _p),
};

const _p = [PluginPermission.variables, PluginPermission.variablesShared];

typedef _Scope = ({String scope, String? messageId});

/// The scope argument at [index], once the plugin may use it.
Future<_Scope> _scope(PluginCall c, int index) async {
  final scope = _parse(c, index);
  await c.require(
    scope.scope == 'shared'
        ? PluginPermission.variablesShared
        : PluginPermission.variables,
  );
  return scope;
}

_Scope _parse(PluginCall c, int index) {
  final raw = c.arg(index);
  if (raw is Map) {
    final scope = raw['scope'];
    if (scope == 'message') {
      final id = raw['id'] ?? c.messageId;
      return (scope: 'message', messageId: id?.toString());
    }
    return (scope: _named(scope), messageId: null);
  }
  if (raw == 'message') return (scope: 'message', messageId: c.messageId);
  return (scope: _named(raw), messageId: null);
}

String _named(Object? scope) =>
    scope == 'global' || scope == 'shared' ? scope as String : 'chat';

/// The store scope behind [s] for the calling plugin.
String _storeScope(PluginCall c, _Scope s) =>
    pluginVariableScope(c.plugin.manifest.compat, s.scope);

Future<Map<String, dynamic>> _read(PluginCall c, _Scope s) =>
    c.host.variables.read(
      c.plugin.id,
      _storeScope(c, s),
      c.host.sessionId,
      messageId: s.messageId,
    );

Future<Object?> _list(PluginCall c) async => _read(c, await _scope(c, 0));

Future<Object?> _get(PluginCall c) async {
  final root = await _read(c, await _scope(c, 1));
  return readVariablePath(root, splitVariablePath(c.arg(0)));
}

Future<void> _write(
  PluginCall c,
  int scopeIndex,
  void Function(Map<String, dynamic> root, List<String> path) change,
) async {
  final s = await _scope(c, scopeIndex);
  final path = splitVariablePath(c.arg(0));
  final storeScope = _storeScope(c, s);
  final root = await c.host.variables.update(
    c.plugin.id,
    storeScope,
    c.host.sessionId,
    (root) => change(root, path),
    messageId: s.messageId,
  );
  if (storeScope != s.scope) {
    // Shared with the other Tavo plugins and the prompt.
    c.host.sharedVariablesChanged(s.scope, root);
  } else if (s.scope == 'chat' || s.scope == 'global') {
    c.host.variablesChanged(c.plugin.id, s.scope, root);
  }
}

Future<Object?> _set(PluginCall c) async {
  final value = jsonClone(c.arg(1));
  await _write(c, 2, (root, path) {
    writeVariablePath(root, path, value);
  });
  return null;
}

Future<Object?> _update(PluginCall c) async {
  final value = jsonClone(c.arg(1));
  await _write(c, 2, (root, path) {
    writeVariablePath(
      root,
      path,
      mergeVariableValue(readVariablePath(root, path), value),
    );
  });
  return null;
}

Future<Object?> _delete(PluginCall c) async {
  var removed = false;
  await _write(c, 1, (root, path) {
    removed = removeVariablePath(root, path);
  });
  return removed;
}
