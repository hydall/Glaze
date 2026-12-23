import 'dart:convert';

/// The chat and global variables of Tavo plugins, kept where the rest of
/// the app keeps its variables, as Tavo does.
///
/// In Tavo a chat has one set of variables: what a plugin sets with
/// `tavo.variable.set(name, value)` the other plugins read, and so does the
/// prompt through `{{getvar::name}}`. A Tavo plugin's `chat` scope is
/// therefore the chat's own variables (the session's `sessionVars`, which
/// `{{getvar}}` reads) and its `global` scope the app's global variables
/// (`{{getglobalvar}}`), one value per variable name.
///
/// Those stores hold text, while a plugin stores any JSON value. A value
/// that is not a string is kept as its JSON text, and its name is listed
/// under [kSharedVariableTypesKey] so it reads back as the value it was:
/// `{{getvar::pwr_now}}` gives the JSON of an object, the plugin gets the
/// object.
///
/// The app's own entries in those stores (anything named `__…`, the chat's
/// name and the like) are not variables: plugins neither see nor write them.
const String kSharedVariableTypesKey = '__variable_types';

/// Names of the app's own entries in a chat's variables.
const Set<String> _appEntries = {
  'sessionName',
  'branchedAt',
  'glaze_beauty_state',
};

/// Whether [name] is one of the app's own entries rather than a variable.
bool isAppVariableEntry(String name) =>
    name.startsWith('__') || _appEntries.contains(name);

/// The variables in [stored] as a plugin sees them.
Map<String, dynamic> readSharedVariables(Map<String, dynamic> stored) {
  final types = _types(stored);
  final out = <String, dynamic>{};
  for (final e in stored.entries) {
    if (e.key.isEmpty || isAppVariableEntry(e.key) || e.value == null) {
      continue;
    }
    final text = e.value is String ? e.value as String : jsonEncode(e.value);
    out[e.key] = types.contains(e.key) ? _decode(text) : text;
  }
  return out;
}

/// Whether plugins see the same variables in [a] and [b].
bool sameSharedVariables(Map<String, String> a, Map<String, String> b) {
  bool covers(Map<String, String> x, Map<String, String> y) => x.entries.every(
    (e) =>
        (isAppVariableEntry(e.key) && e.key != kSharedVariableTypesKey) ||
        y[e.key] == e.value,
  );
  return identical(a, b) || (covers(a, b) && covers(b, a));
}

/// Adds to [stored] the variables a Tavo plugin kept to itself before they
/// were shared. A name already in use keeps its value.
void adoptOwnVariables(Map<String, dynamic> stored, Map<String, dynamic> own) {
  final shared = readSharedVariables(stored);
  writeSharedVariables(stored, {
    for (final e in own.entries)
      if (e.key.isNotEmpty && !isAppVariableEntry(e.key)) e.key: e.value,
    ...shared,
  });
}

/// Throws when a plugin may not use one of [names].
void checkSharedVariableNames(Iterable<String> names) {
  for (final name in names) {
    if (name.isEmpty || isAppVariableEntry(name)) {
      throw ArgumentError('"$name" is not a variable name a plugin may use');
    }
  }
}

/// Writes [root], a plugin's view of the variables, back into [stored]:
/// changed and new variables are set, removed ones dropped. The app's own
/// entries are left as they are; a plugin naming one gets an error.
void writeSharedVariables(
  Map<String, dynamic> stored,
  Map<String, dynamic> root,
) {
  checkSharedVariableNames(root.keys);
  final types = _types(stored);
  final before = readSharedVariables(stored);
  for (final name in before.keys) {
    if (!root.containsKey(name)) {
      stored.remove(name);
      types.remove(name);
    }
  }
  for (final e in root.entries) {
    final value = e.value;
    if (value == null) {
      stored.remove(e.key);
      types.remove(e.key);
    } else if (value is String) {
      stored[e.key] = value;
      types.remove(e.key);
    } else {
      stored[e.key] = jsonEncode(value);
      types.add(e.key);
    }
  }
  if (types.isEmpty) {
    stored.remove(kSharedVariableTypesKey);
  } else {
    stored[kSharedVariableTypesKey] = jsonEncode(types.toList()..sort());
  }
}

Set<String> _types(Map<String, dynamic> stored) {
  final raw = stored[kSharedVariableTypesKey];
  try {
    final list = raw is String ? jsonDecode(raw) : raw;
    if (list is List) return {for (final x in list) '$x'};
  } catch (_) {
    // A broken list: every value reads as text.
  }
  return {};
}

/// The JSON value [text] holds, or the text itself when a `{{setvar}}` has
/// since stored plain text under the name.
Object? _decode(String text) {
  try {
    return jsonDecode(text);
  } catch (_) {
    return text;
  }
}

/// The store scope behind [scope] (`chat`, `global`, …) of a plugin whose
/// manifest says [compat]: a Tavo plugin's `chat` and `global` are the
/// shared ones (`PluginVariableStore.tavoChatScope` / `.tavoGlobalScope`).
String pluginVariableScope(String? compat, String scope) {
  if (compat != 'tavo') return scope;
  return switch (scope) {
    'chat' => 'tavoChat',
    'global' => 'tavoGlobal',
    _ => scope,
  };
}
