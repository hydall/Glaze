import 'package:freezed_annotation/freezed_annotation.dart';

part 'preset.freezed.dart';
part 'preset.g.dart';

/// [PresetBlock.insertionMode] of the `summary` block alone: the summary goes
/// into the history in place of the messages it covers, one message per
/// unbroken run of blocks, in story order. See `docs/INVARIANTS.md` INV-S6.
const summaryInPlaceInsertion = 'in_place';

@freezed
abstract class PresetBlock with _$PresetBlock {
  const factory PresetBlock({
    required String id,
    required String name,
    required String role,
    required String content,
    @Default(true) bool enabled,
    @Default(false) bool isStashed,
    @Default(false) bool isStatic,
    @Default('relative') String insertionMode,
    int? depth,
    String? prefix,

    /// When true, this block's content is appended (after macro expansion) to
    /// the last user-role message in the chat history at prompt-assembly time.
    /// The block's own `role` is ignored in this mode — content is always
    /// merged into the last user message. If no user message exists in
    /// history, the block is silently dropped. See docs/INVARIANTS.md.
    @Default(false) bool appendToLastMessage,

    /// Id of the [PresetBlockFolder] this block belongs to, or null when it
    /// sits at the top level. Membership is always explicit — it is never
    /// inferred from the block's name or content. A reference to a folder the
    /// preset does not declare is ignored, and the block renders top-level.
    String? folderId,
  }) = _PresetBlock;

  factory PresetBlock.fromJson(Map<String, dynamic> json) =>
      _$PresetBlockFromJson(_normalizeBlock(json));
}

/// A user-created folder grouping blocks inside one preset.
///
/// Folders are declared data, never parsed out of block names or content: a
/// preset has exactly the folders its JSON lists, so a preset written by
/// another frontend never grows folders on import, and a Glaze preset opened
/// elsewhere is still a plain block list.
@freezed
abstract class PresetBlockFolder with _$PresetBlockFolder {
  const factory PresetBlockFolder({
    required String id,
    required String name,

    /// Disabling a folder takes every block in it out of the prompt, without
    /// touching the blocks' own switches.
    @Default(true) bool enabled,

    /// Pick-one folder: at most one of its blocks is enabled, and the editor
    /// offers radio buttons instead of switches. Default is the checklist
    /// folder, where every block toggles on its own.
    @Default(false) bool exclusive,
  }) = _PresetBlockFolder;

  factory PresetBlockFolder.fromJson(Map<String, dynamic> json) =>
      _$PresetBlockFolderFromJson(json);
}

@freezed
abstract class PresetRegex with _$PresetRegex {
  const factory PresetRegex({
    required String id,
    required String name,
    required String regex,
    @Default('') String replacement,
    @Default('') String trimOut,
    @Default([1, 2]) List<int> placement,
    @Default([1, 2]) List<int> ephemerality,
    @Default(false) bool disabled,
    @Default('0') String macroRules,
    int? minDepth,
    int? maxDepth,
    @Default(false) bool markdownOnly,
    @Default(false) bool promptOnly,
    @Default(false) bool runOnEdit,
    @Default(false) bool memoryBookRetrieval,
    @Default(0) int substituteRegex,

    /// Folder of the owning preset's [Preset.regexFolders] this script is filed
    /// in. Only a preset's scripts use it — global scripts are filed through
    /// the shared folder layer. Null, or an id the preset no longer declares,
    /// means the script sits at the top of the preset's scripts.
    String? folderId,
  }) = _PresetRegex;

  factory PresetRegex.fromJson(Map<String, dynamic> json) =>
      _$PresetRegexFromJson(_normalizeRegex(json));
}

/// A folder inside a preset's regex scripts, stored with the preset. It only
/// groups scripts for the list: they still run in [Preset.regexes] order.
@freezed
abstract class PresetRegexFolder with _$PresetRegexFolder {
  const factory PresetRegexFolder({required String id, required String name}) =
      _PresetRegexFolder;

  factory PresetRegexFolder.fromJson(Map<String, dynamic> json) =>
      _$PresetRegexFolderFromJson(json);
}

@freezed
abstract class Preset with _$Preset {
  const factory Preset({
    required String id,
    required String name,
    String? author,

    /// Cover image shown on the preset cards. Either a path to a user-picked
    /// file under the Glaze data dir, or a bundled `assets/...` path carried
    /// over from a featured preset (e.g. when one is cloned). Null = no cover;
    /// featured presets resolve theirs from their fixed id instead.
    String? imagePath,
    @Default([]) List<PresetBlock> blocks,

    /// Folders the blocks may reference by [PresetBlock.folderId]. Empty for
    /// every preset that does not declare any.
    @Default([]) List<PresetBlockFolder> blockFolders,
    @Default([]) List<PresetRegex> regexes,

    /// Folders the scripts in [regexes] may reference by
    /// [PresetRegex.folderId].
    @Default([]) List<PresetRegexFolder> regexFolders,
    @Default(false) bool reasoningEnabled,
    String? reasoningStart,
    String? reasoningEnd,
    String? guidedGenerationPrompt,
    String? guidedImpersonationPrompt,
    String? impersonationPrompt,
    String? summaryPrompt,

    /// NoAssistant mode, as the Vue preset had it: the chat history goes out
    /// as one assistant message with speaker prefixes, and the preset blocks
    /// around it merge into [mergeRole] runs — see
    /// `converters/no_assistant.dart`. Key names match the Vue export.
    @Default(false) bool noAssistant,
    @Default('system') String mergeRole,
    @Default('') String stopString,
    @Default('') String userPrefix,
    @Default('') String charPrefix,
    @Default('assistant') String squashRole,

    /// Emits every block of this preset as an API message even when macro
    /// expansion leaves no visible content. Off by default to avoid
    /// accidental blank turns. See docs/INVARIANTS.md INV-PS10.
    @Default(false) bool sendEmptyBlocks,
    @Default(0) int createdAt,
  }) = _Preset;

  factory Preset.fromJson(Map<String, dynamic> json) =>
      _$PresetFromJson(_normalizePreset(json));
}

/// Canonical ids that always represent system (non-editable) blocks.
const _staticBlockIds = <String>{
  'worldInfoBefore',
  'worldInfoAfter',
  'char_card',
  'char_personality',
  'user_persona',
  'scenario',
  'example_dialogue',
  'chat_history',
  'summary',
  'authors_note',
  'guided_generation',
  'memory',
};

Map<String, dynamic> _normalizeBlock(Map<String, dynamic> json) {
  final n = Map<String, dynamic>.from(json);
  n['enabled'] = _coerceBool(n['enabled'], true);
  n['isStashed'] = _coerceBool(n['isStashed'], false);
  // Auto-promote known system block ids to isStatic=true so existing presets
  // created before this field was introduced are handled correctly.
  final id = n['id'] as String?;
  final alreadyStatic = _coerceBool(n['isStatic'], false);
  n['isStatic'] = alreadyStatic || (id != null && _staticBlockIds.contains(id));
  n['appendToLastMessage'] = _coerceBool(n['appendToLastMessage'], false);
  n['depth'] = _coerceInt(n['depth']);
  // Bring the guided-generation wrapper to parity with hydall/Glaze. Presets
  // still carrying the legacy '[System Note: {{guidance}}]' default (i.e.
  // never customized) are upgraded to the Glaze wording so guided
  // generation/swipe reads identically. Customized content is left untouched.
  if (id == 'guided_generation' &&
      (n['content'] as String?) == '[System Note: {{guidance}}]') {
    n['content'] =
        '[Generate your next reply according to these instructions: {{guidance}}]';
  }
  return n;
}

Map<String, dynamic> _normalizeRegex(Map<String, dynamic> json) {
  final n = Map<String, dynamic>.from(json);

  // ST key mappings → canonical Glaze keys (defensive for direct fromJson calls)
  if (!n.containsKey('name') ||
      (n['name'] is String && (n['name'] as String).isEmpty)) {
    final stName = n['scriptName'];
    if (stName is String && stName.isNotEmpty) n['name'] = stName;
  }
  if (!n.containsKey('regex') ||
      (n['regex'] is String && (n['regex'] as String).isEmpty)) {
    final stRegex = n['findRegex'];
    if (stRegex is String && stRegex.isNotEmpty) n['regex'] = stRegex;
  }
  if (!n.containsKey('replacement') ||
      (n['replacement'] is String && (n['replacement'] as String).isEmpty)) {
    final stRepl = n['replaceString'];
    if (stRepl is String) n['replacement'] = stRepl;
  }
  if (!n.containsKey('trimOut') ||
      (n['trimOut'] is String && (n['trimOut'] as String).isEmpty)) {
    n['trimOut'] = _joinTrimForNormalize(n['trimStrings']);
  }

  n['disabled'] = _coerceBool(n['disabled'], false);
  n['minDepth'] = _coerceInt(n['minDepth']);
  n['maxDepth'] = _coerceInt(n['maxDepth']);
  n['macroRules'] = _coerceString(n['macroRules'], '0');
  n['markdownOnly'] = _coerceBool(n['markdownOnly'], false);
  n['promptOnly'] = _coerceBool(n['promptOnly'], false);
  n['runOnEdit'] = _coerceBool(n['runOnEdit'], false);
  n['memoryBookRetrieval'] = _coerceBool(
    n['memoryBookRetrieval'] ?? n['memory_book_retrieval'],
    false,
  );
  n['substituteRegex'] = _coerceInt(n['substituteRegex']) ?? 0;
  if (n['placement'] is List) {
    n['placement'] = _migrateGlazePlacementIds(
      (n['placement'] as List)
          .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 1)
          .toList(),
    );
  }
  return n;
}

/// Maps legacy Glaze WI placement (4) to SillyTavern World Info (5).
/// Does not remap 5→6 so ST-imported WI scripts (placement 5) stay valid.
List<int> _migrateGlazePlacementIds(List<int> placement) {
  return placement.map((p) => p == 4 ? 5 : p).toList();
}

String _joinTrimForNormalize(dynamic trim) {
  if (trim is List) {
    return trim.whereType<String>().join('\n');
  }
  if (trim is String) return trim;
  return '';
}

Map<String, dynamic> _normalizePreset(Map<String, dynamic> json) {
  final n = Map<String, dynamic>.from(json);
  n['reasoningEnabled'] = _coerceBool(n['reasoningEnabled'], false);
  n['noAssistant'] = _coerceBool(n['noAssistant'], false);
  for (final key in const ['stopString', 'userPrefix', 'charPrefix']) {
    n[key] = _coerceString(n[key], '');
  }
  // Vue stored '' for "unset"; both fall back to its defaults.
  final mergeRole = n['mergeRole'];
  n['mergeRole'] = mergeRole is String && mergeRole.isNotEmpty
      ? mergeRole
      : 'system';
  final squashRole = n['squashRole'];
  n['squashRole'] = squashRole is String && squashRole.isNotEmpty
      ? squashRole
      : 'assistant';
  // The switch used to live on each block: a preset saved before it moved
  // keeps sending empty blocks if any of its blocks had it on.
  n['sendEmptyBlocks'] = n.containsKey('sendEmptyBlocks')
      ? _coerceBool(n['sendEmptyBlocks'], false)
      : _anyBlockSendsEmpty(n['blocks']);
  n['createdAt'] = _coerceInt(n['createdAt']) ?? 0;
  return n;
}

bool _anyBlockSendsEmpty(dynamic blocks) =>
    blocks is List &&
    blocks.any((b) => b is Map && _coerceBool(b['sendEmptyBlock'], false));

int? _coerceInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

bool _coerceBool(dynamic v, bool fallback) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  return fallback;
}

String _coerceString(dynamic v, String fallback) {
  if (v is String) return v;
  return fallback;
}

/// Per-character and per-chat preset bindings.
///
/// Shape mirrors [PersonaConnections]:
///   `character`: charId → presetId  (one preset per character)
///   `chat`:      sessionId → presetId  (one preset per chat session)
@freezed
abstract class PresetConnections with _$PresetConnections {
  const factory PresetConnections({
    @Default({}) Map<String, String> character,
    @Default({}) Map<String, String> chat,
  }) = _PresetConnections;

  factory PresetConnections.fromJson(Map<String, dynamic> json) =>
      _$PresetConnectionsFromJson(json);
}
