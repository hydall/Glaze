import 'dart:convert';
import 'dart:io';

// Pinned via dependency_overrides to keep Windows builds green; see docs/BUILD_NOTES.md.
// ignore: depend_on_referenced_packages
import 'package:path_provider/path_provider.dart';

import '../../../../core/llm/lorebook_activation.dart';
import '../../../../core/models/character.dart';
import '../../../../core/models/chat_message.dart';
import '../../../../core/models/lorebook.dart';
import '../../../../core/services/chat_import_export.dart';
import '../../../../core/state/active_selection_provider.dart';
import '../../../../core/state/db_provider.dart';
import '../../../../core/state/lorebook_provider.dart';
import '../../../../core/utils/time_helpers.dart';
import '../../../chat/chat_actions_service.dart';
import '../../../chat/chat_provider.dart';
import '../../../chat/chat_session_service.dart';
import '../../../chat_history/chat_history_provider.dart';
import '../../models/plugin_manifest.dart';
import '../plugin_api.dart';
import 'files_api.dart';
import 'shapes.dart';

/// `glaze.chats.*`. A chat is one session of one character; its id is the
/// session id.
Map<String, PluginMethod> chatsApi() => {
  'chats.current': const PluginMethod(_current, permission: _messages),
  'chats.get': const PluginMethod(_get),
  'chats.find': const PluginMethod(
    _find,
    permission: PluginPermission.chatsRead,
  ),
  'chats.create': const PluginMethod(
    _create,
    permission: PluginPermission.chatsCreate,
    summary: 'plugins_consent_chat_create',
  ),
  'chats.update': const PluginMethod(_update),
  'chats.open': const PluginMethod(
    _open,
    permission: PluginPermission.chatsRead,
  ),
  'chats.copy': const PluginMethod(_copy),
  'chats.remove': const PluginMethod(
    _remove,
    permission: PluginPermission.chatsDelete,
    summary: 'plugins_consent_chat_remove',
  ),
  'chats.export': const PluginMethod(
    _export,
    permission: PluginPermission.files,
  ),
  'chats.inspectImport': const PluginMethod(
    _inspectImport,
    permission: PluginPermission.files,
  ),
  'chats.import': const PluginMethod(
    _import,
    permission: PluginPermission.files,
  ),
};

const _messages = PluginPermission.messages;

/// The open chat is covered by `messages`; any other needs `chats.read`.
Future<ChatSession?> _readable(PluginCall c, String id) async {
  await c.require(
    id == c.host.sessionId ? _messages : PluginPermission.chatsRead,
  );
  return _session(c, id);
}

Future<ChatSession?> _session(PluginCall c, String id) async {
  final open = c.ref.read(chatProvider(c.host.charId)).value?.session;
  if (open?.id == id) return open;
  return c.ref.read(chatRepoProvider).getById(id);
}

/// Every lorebook that applies to [s] under [activations]: the ones attached
/// to the chat, the character's own (a card's embedded book among them) and
/// the global ones, as generation resolves them (`activeLorebooksFor`).
List<Lorebook> _activeLorebooks(
  ChatSession s,
  Character? character,
  List<Lorebook> books,
  LorebookActivations activations,
) => activeLorebooksFor(
  lorebooks: books,
  charId: s.characterId,
  charGroupId: character?.variantGroupId,
  charWorld: character?.world,
  chatId: s.id,
  activations: activations,
);

/// The `glaze.chats` object for [s]. Its `lorebooks` are every book that
/// applies to the chat, as in Tavo, where a card's lorebook shows up there
/// too; an update attaches only the ones that do not already apply.
///
/// Lorebooks that cannot be read are an error, not an empty list, which a
/// plugin could write back; [skipUnreadableLorebooks] leaves `lorebooks` out
/// instead.
Future<Map<String, Object?>> chatJson(
  PluginApiHost host,
  ChatSession s, {
  bool skipUnreadableLorebooks = false,
}) async {
  final ref = host.ref;
  final character = await ref
      .read(characterRepoProvider)
      .getById(s.characterId);
  List<Lorebook>? books;
  try {
    books = await ref.read(lorebooksProvider.future);
  } catch (_) {
    if (!skipUnreadableLorebooks) rethrow;
  }
  final persona = ref.read(
    effectivePersonaForChatProvider((charId: s.characterId, sessionId: s.id)),
  );
  final preset = ref.read(
    effectivePresetForChatProvider((charId: s.characterId, sessionId: s.id)),
  );
  final active = books == null
      ? null
      : _activeLorebooks(
          s,
          character,
          books,
          ref.read(lorebookActivationsProvider),
        );
  return {
    'id': s.id,
    'characterId': s.characterId,
    'index': s.sessionIndex,
    'name': s.sessionVars['sessionName'] ?? '',
    'characters': [if (character != null) characterSummary(character)],
    'persona': persona == null
        ? null
        : {'id': persona.id, 'name': personaName(persona)},
    'preset': preset == null ? null : {'id': preset.id, 'name': preset.name},
    if (active != null)
      'lorebooks': [
        for (final b in active) {'id': b.id, 'name': b.name},
      ],
    'messageCount': s.messages.length,
    'updatedAt': s.updatedAt,
    'current': s.id == host.sessionId,
  };
}

Future<Object?> _current(PluginCall c) async {
  final s = c.ref.read(chatProvider(c.host.charId)).value?.session;
  return s == null ? null : chatJson(c.host, s);
}

Future<Object?> _get(PluginCall c) async {
  final s = await _readable(c, c.requireString(0, 'id'));
  return s == null ? null : chatJson(c.host, s);
}

Future<Object?> _find(PluginCall c) async {
  final options = c.mapArg(0);
  final name = options['name'];
  final characterId = options['characterId']?.toString();
  final all = await c.ref.read(chatRepoProvider).getAllSessionMetadata();
  return [
    for (final m in all)
      if ((characterId == null || m.characterId == characterId) &&
          (name is! String ||
              nameMatches(m.sessionName ?? '', name, options['match'])))
        {
          'id': m.sessionId,
          'characterId': m.characterId,
          'index': m.sessionIndex,
          'name': m.sessionName ?? '',
          'messageCount': m.messageCount,
          'updatedAt': m.updatedAt,
          'current': m.sessionId == c.host.sessionId,
        },
  ];
}

Future<Object?> _create(PluginCall c) async {
  final data = c.mapArg(0);
  final characterId = data['characterId']?.toString() ?? c.host.charId;
  if (await c.ref.read(characterRepoProvider).getById(characterId) == null) {
    throw PluginApiError('not_found', 'No character $characterId');
  }
  final session = await ChatSessionService(c.ref).createNewSession(characterId);
  final name = data['name'];
  if (name is String && name.trim().isNotEmpty) {
    await c.ref
        .read(chatHistoryProvider.notifier)
        .renameSession(session.id, name.trim());
  }
  c.ref.invalidate(chatHistoryProvider);
  return session.id;
}

Future<Object?> _update(PluginCall c) async {
  final data = c.mapArg(0);
  final id = data['id']?.toString() ?? c.requireSession();
  if (id != c.host.sessionId) {
    await c.require(
      PluginPermission.chatsUpdate,
      'plugins_consent_chat_update',
    );
  } else {
    await c.require(_messages);
  }
  final session = await _session(c, id);
  if (session == null) {
    throw PluginApiError('not_found', 'No chat $id');
  }
  final name = data['name'];
  if (name is String) {
    await c.ref.read(chatHistoryProvider.notifier).renameSession(id, name);
  }
  String? refId(Object? v) => v is Map ? v['id']?.toString() : v?.toString();
  if (data.containsKey('persona')) {
    setPersonaConnectionRef(c.ref, 'chat', id, refId(data['persona']));
  }
  if (data.containsKey('preset')) {
    setPresetConnectionRef(c.ref, 'chat', id, refId(data['preset']));
  }
  if (data['lorebooks'] is List) {
    final requested = [
      for (final b in data['lorebooks'] as List)
        if (refId(b) case final String bookId) bookId,
    ];
    final character = await c.ref
        .read(characterRepoProvider)
        .getById(session.characterId);
    final books = await c.ref.read(lorebooksProvider.future);
    final current = c.ref.read(lorebookActivationsProvider);
    final chat = {...current.chat}..remove(id);
    final own = current.chat[id] ?? const <String>[];
    // What applies to the chat on its own: the global and character-bound
    // books and those matching the character's world. A chat-scoped mirror
    // pointing at this chat is the chat's own attachment (the scope fields
    // mirror the activation maps), not an inherited book, so it must not
    // count here.
    final inherited = {
      for (final b in activeLorebooksFor(
        lorebooks: [
          for (final b in books)
            if (b.activationScope == 'chat' && b.activationTargetId == id)
              b.copyWith(activationScope: 'global', activationTargetId: null)
            else
              b,
        ],
        charId: session.characterId,
        charGroupId: character?.variantGroupId,
        charWorld: character?.world,
        chatId: id,
        activations: current.copyWith(chat: chat),
      ))
        b.id,
    };
    // The list carries the inherited books too; only the rest are the chat's
    // own attachments. Books it already had stay, so writing the list back
    // keeps them in the activation map.
    final next = [
      for (final bookId in requested)
        if (own.contains(bookId) || !inherited.contains(bookId)) bookId,
    ];
    if (next.isEmpty) {
      chat.remove(id);
    } else {
      chat[id] = next;
    }
    final updated = current.copyWith(chat: chat);
    // A book this update detaches keeps applying through its own chat-scoped
    // mirror, so point that mirror at whatever still links it. Write the
    // mirror before publishing the new map: the other order would briefly
    // leave a detached book active through a stale mirror.
    final rebind = <String, ({String scope, String? targetId})>{};
    for (final book in books) {
      if (next.contains(book.id)) continue;
      if (book.activationScope != 'chat' || book.activationTargetId != id) {
        continue;
      }
      final characters = updated.character.entries
          .where((e) => e.value.contains(book.id))
          .map((e) => e.key)
          .toList();
      final chats = updated.chat.entries
          .where((e) => e.value.contains(book.id))
          .map((e) => e.key)
          .toList();
      rebind[book.id] = (
        scope: characters.isNotEmpty
            ? 'character'
            : chats.isNotEmpty
            ? 'chat'
            : 'global',
        targetId: characters.isNotEmpty
            ? characters.first
            : chats.isNotEmpty
            ? chats.first
            : null,
      );
    }
    if (rebind.isNotEmpty) {
      await c.ref.read(lorebookRepoProvider).setActivationTargets(rebind);
      // Reload the books before publishing the map so a reader never sees the
      // new attachments against the old mirrors.
      c.ref.invalidate(lorebooksProvider);
      await c.ref.read(lorebooksProvider.future);
    }
    // Links may have changed while the mirrors were written: apply this
    // update to the map as it is now, keeping what others did to this chat.
    final latest = c.ref.read(lorebookActivationsProvider);
    final now = latest.chat[id] ?? const <String>[];
    final merged = [
      for (final b in next)
        if (!own.contains(b) || now.contains(b)) b,
      for (final b in now)
        if (!own.contains(b) && !next.contains(b)) b,
    ];
    final published = latest.copyWith(
      chat: {
        for (final e in latest.chat.entries)
          if (e.key != id) e.key: e.value,
        if (merged.isNotEmpty) id: merged,
      },
    );
    c.ref.read(lorebookActivationsProvider.notifier).state = published;
    await saveLorebookActivations(published);
  }
  return id;
}

Future<Object?> _open(PluginCall c) async {
  final id = c.requireString(0, 'id');
  final session = await _session(c, id);
  if (session == null) return null;
  if (id == c.host.sessionId) return id;
  if (session.characterId == c.host.charId) {
    await c.ref
        .read(chatProvider(c.host.charId).notifier)
        .switchSession(session.sessionIndex);
  } else {
    await c.host.ui.openChat(session.characterId, session.sessionIndex);
  }
  return id;
}

Future<ChatSession> _insertCopy(
  PluginCall c,
  String characterId,
  List<ChatMessage> messages, {
  Map<String, String> sessionVars = const {},
}) async {
  final repo = c.ref.read(chatRepoProvider);
  final existing = await repo.getByCharacterId(characterId);
  var index =
      existing.fold<int>(0, (m, s) => s.sessionIndex > m ? s.sessionIndex : m) +
      1;
  while (true) {
    final session = ChatSession(
      id: '${characterId}_$index',
      characterId: characterId,
      sessionIndex: index,
      messages: messages,
      sessionVars: sessionVars,
      updatedAt: currentTimestampSeconds(),
    );
    if (await repo.insertIfAbsent(session)) {
      ChatSessionService.updateCache(session);
      c.ref.invalidate(chatHistoryProvider);
      return session;
    }
    index++;
  }
}

Future<Object?> _copy(PluginCall c) async {
  final id = c.requireString(0, 'id');
  final source = await _readable(c, id);
  if (source == null) throw PluginApiError('not_found', 'No chat $id');
  await c.require(PluginPermission.chatsCreate, 'plugins_consent_chat_copy');
  final copy = await _insertCopy(
    c,
    source.characterId,
    source.messages,
    sessionVars: source.sessionVars,
  );
  return copy.id;
}

Future<Object?> _remove(PluginCall c) async {
  final id = c.requireString(0, 'id');
  if (await _session(c, id) == null) return null;
  await c.ref.read(chatHistoryProvider.notifier).deleteSession(id);
  return id;
}

Future<Object?> _export(PluginCall c) async {
  final id = c.arg(0)?.toString() ?? c.requireSession();
  final session = await _readable(c, id);
  if (session == null) throw PluginApiError('not_found', 'No chat $id');
  final character = await c.ref
      .read(characterRepoProvider)
      .getById(session.characterId);
  if (character == null) throw PluginApiError('not_found', 'No character');
  final persona = c.ref.read(
    effectivePersonaForChatProvider((
      charId: session.characterId,
      sessionId: session.id,
    )),
  );
  final tmp = await getTemporaryDirectory();
  final result = await exportChatAsJsonl(
    session: session,
    character: character,
    outputDir: tmp.path,
    userName: persona == null ? 'User' : personaName(persona),
  );
  final file = File(result.filePath);
  final bytes = await file.readAsBytes();
  await file.delete().catchError((_) => file);
  return savePluginFile(
    c,
    '${safeFileName(character.name, 'chat')} ${session.sessionIndex}.jsonl',
    bytes,
  );
}

Future<ChatImportResult> _readImport(PluginCall c) async {
  final bytes = await readPluginFile(c, c.requireString(0, 'path'));
  try {
    return importChatFromJsonlString(utf8.decode(bytes));
  } catch (e) {
    throw PluginApiError('invalid_file', 'Not a chat file: $e');
  }
}

Future<Object?> _inspectImport(PluginCall c) async {
  final result = await _readImport(c);
  return {'messageCount': result.messages.length, 'userName': result.userName};
}

Future<Object?> _import(PluginCall c) async {
  final result = await _readImport(c);
  await c.require(PluginPermission.chatsCreate, 'plugins_consent_chat_import');
  final characterId = c.mapArg(1)['characterId']?.toString() ?? c.host.charId;
  final saved = await c.ref
      .read(chatActionsServiceProvider)
      .importChatFromResult(characterId, result);
  return saved.sessionId;
}
