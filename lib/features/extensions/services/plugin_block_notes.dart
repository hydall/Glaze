/// What the chat's plugins tell every ExtBlock on their own.
///
/// A Tavo plugin with something the blocks should know (what the characters
/// wear, where the scene is) keeps it as plain text in the chat variable
/// [pluginBlockNoteVariable]. The text goes into the request of each block
/// that asks the model, so blocks — the ones imported from SillyTavern too —
/// need no `{{getvar}}` of their own.
///
/// Only this variable is read, never the rest: plugins also keep keys and
/// logs in their variables.
library;

const String _prefix = 'extblocks_';

/// The most of one plugin's text a request takes.
const int kPluginBlockNoteMaxLength = 8000;

/// `extblocks_` and the plugin's id, with `_` for everything but letters and
/// digits: `pusya.wardrobe` writes `extblocks_pusya_wardrobe`. A dot in a
/// variable's name would be a path inside it.
String pluginBlockNoteVariable(String pluginId) =>
    '$_prefix${pluginId.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}';

/// Whether any plugin has left a text in [sessionVars].
bool hasPluginBlockNotes(Map<String, String> sessionVars) => sessionVars.entries
    .any((e) => e.key.startsWith(_prefix) && e.value.trim().isNotEmpty);

/// The part of a block's instructions that carries the texts of [pluginIds],
/// or an empty string. The caller passes the plugins that are on: a variable
/// outlives its plugin, and its text must not.
String pluginBlockNotes(
  Map<String, String> sessionVars,
  Iterable<String> pluginIds,
) {
  final notes = <String>[];
  for (final name in {
    for (final id in pluginIds) pluginBlockNoteVariable(id),
  }) {
    final text = sessionVars[name]?.trim() ?? '';
    if (text.isEmpty) continue;
    notes.add(
      text.length > kPluginBlockNoteMaxLength
          ? text.substring(0, kPluginBlockNoteMaxLength)
          : text,
    );
  }
  if (notes.isEmpty) return '';
  return 'Current facts about the scene, for reference (use them where they '
      'matter, do not repeat them as they are):\n${notes.join('\n\n')}';
}
