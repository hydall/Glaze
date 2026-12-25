import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/folder.dart';
import '../models/lorebook.dart';
import 'db_provider.dart';
import 'folder_provider.dart';
import 'lorebook_auto_index_provider.dart';
import 'shared_prefs_provider.dart';

final lorebooksProvider =
    AsyncNotifierProvider<LorebooksNotifier, List<Lorebook>>(
      LorebooksNotifier.new,
    );

final lorebookSettingsProvider = StateProvider<LorebookGlobalSettings>((ref) {
  return const LorebookGlobalSettings();
});

final lorebookActivationsProvider = StateProvider<LorebookActivations>((ref) {
  return const LorebookActivations();
});

Future<void> loadLorebookActivations(WidgetRef ref) async {
  final prefs = await ref.read(sharedPreferencesProvider.future);
  final raw = prefs.getString('lorebookActivations');
  if (raw != null) {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final charMap = <String, List<String>>{};
      final chatMap = <String, List<String>>{};

      final char = decoded['character'] as Map<String, dynamic>?;
      if (char != null) {
        for (final e in char.entries) {
          if (e.value is List) {
            charMap[e.key] = (e.value as List)
                .map((v) => v.toString())
                .toList();
          }
        }
      }

      final chat = decoded['chat'] as Map<String, dynamic>?;
      if (chat != null) {
        for (final e in chat.entries) {
          if (e.value is List) {
            chatMap[e.key] = (e.value as List)
                .map((v) => v.toString())
                .toList();
          }
        }
      }

      ref.read(lorebookActivationsProvider.notifier).state =
          LorebookActivations(character: charMap, chat: chatMap);
    } catch (_) {}
  }
}

Future<void> saveLorebookActivations(
  LorebookActivations activations, [
  SharedPreferences? prefs,
]) async {
  prefs ??= await SharedPreferences.getInstance();
  await prefs.setString(
    'lorebookActivations',
    jsonEncode(activations.toJson()),
  );
}

Future<void> loadLorebookSettings(WidgetRef ref) async {
  final prefs = await ref.read(sharedPreferencesProvider.future);
  final settingsJson = prefs.getString('lorebookSettings');
  if (settingsJson != null) {
    try {
      final settings = LorebookGlobalSettings.fromJson(
        jsonDecode(settingsJson) as Map<String, dynamic>,
      );
      ref.read(lorebookSettingsProvider.notifier).state = settings;
    } catch (_) {}
  }
}

Future<void> saveLorebookSettings(
  LorebookGlobalSettings settings, [
  SharedPreferences? prefs,
]) async {
  prefs ??= await SharedPreferences.getInstance();
  await prefs.setString('lorebookSettings', jsonEncode(settings.toJson()));
}

/// The overrides a book starts from when it first gets settings of its own:
/// the global values it was following.
LorebookSettings lorebookSettingsFromGlobal(LorebookGlobalSettings g) =>
    LorebookSettings(
      recursiveScan: g.recursiveScan,
      caseSensitive: g.caseSensitive,
      matchWholeWords: g.matchWholeWords ? 'true' : 'false',
      vectorThreshold: g.vectorThreshold,
      vectorTopK: g.vectorTopK,
    );

class LorebooksNotifier extends AsyncNotifier<List<Lorebook>> {
  @override
  Future<List<Lorebook>> build() async {
    final repo = ref.read(lorebookRepoProvider);
    return repo.getAll();
  }

  Future<void> addLorebook(Lorebook lorebook) async {
    final repo = ref.read(lorebookRepoProvider);
    await repo.put(lorebook);
    await _syncActivationToPrefs(lorebook);
    ref.invalidateSelf();
    _autoIndex(lorebook.id);
  }

  Future<void> put(Lorebook lorebook) async {
    final repo = ref.read(lorebookRepoProvider);
    await repo.put(lorebook);
    debugPrint(
      '[lorebook_provider] put id=${lorebook.id} name=${lorebook.name} '
      'entries=${lorebook.entries.length} scope=${lorebook.activationScope} '
      'target=${lorebook.activationTargetId}',
    );
    await _syncActivationToPrefs(lorebook);
    ref.invalidateSelf();
    _autoIndex(lorebook.id);
  }

  /// Writes a chunk of lorebooks in one batch and refreshes the list once —
  /// the mass-import counterpart of [put] (every imported card can bring its
  /// own embedded character book).
  Future<void> putAll(List<Lorebook> lorebooks) async {
    if (lorebooks.isEmpty) return;
    final repo = ref.read(lorebookRepoProvider);
    await repo.putAll(lorebooks);
    await _syncActivationsToPrefs(lorebooks);
    ref.invalidateSelf();
    for (final lorebook in lorebooks) {
      _autoIndex(lorebook.id);
    }
  }

  Future<void> updateLorebook(Lorebook lorebook) async {
    final repo = ref.read(lorebookRepoProvider);
    await repo.put(lorebook);
    await _syncActivationToPrefs(lorebook);
    ref.invalidateSelf();
    _autoIndex(lorebook.id);
  }

  /// Hands a saved book to the background indexer, which does nothing unless
  /// the global "Auto-index vectors" switch is on.
  void _autoIndex(String lorebookId) =>
      ref.read(lorebookAutoIndexerProvider.notifier).schedule(lorebookId);

  /// Rewrites the settings of the stored book, starting from the global values
  /// when it has none of its own. Returns the saved book, or null when it is
  /// gone.
  Future<Lorebook?> updateSettings(
    String id,
    LorebookSettings Function(LorebookSettings settings) change,
  ) async {
    final book = await ref.read(lorebookRepoProvider).getById(id);
    if (book == null || !ref.mounted) return null;
    final settings =
        book.settings ??
        lorebookSettingsFromGlobal(ref.read(lorebookSettingsProvider));
    final updated = book.copyWith(settings: change(settings));
    await updateLorebook(updated);
    return updated;
  }

  Future<void> _syncActivationToPrefs(Lorebook lorebook) =>
      _syncActivationsToPrefs([lorebook]);

  /// Activates every character/chat-scoped book in [lorebooks] and persists the
  /// activation map **once**. Doing it per book re-serialized the whole map for
  /// every imported card, which is what made a mass import crawl.
  Future<void> _syncActivationsToPrefs(Iterable<Lorebook> lorebooks) async {
    final current = ref.read(lorebookActivationsProvider);
    final charMap = <String, List<String>>{
      for (final e in current.character.entries) e.key: List<String>.from(e.value),
    };
    final chatMap = <String, List<String>>{
      for (final e in current.chat.entries) e.key: List<String>.from(e.value),
    };

    var changed = false;
    for (final lorebook in lorebooks) {
      final targetId = lorebook.activationTargetId;
      if (targetId == null) continue;
      final scope = lorebook.activationScope;
      if (scope != 'character' && scope != 'chat') continue;

      final map = scope == 'character' ? charMap : chatMap;
      final list = map.putIfAbsent(targetId, () => <String>[]);
      if (list.contains(lorebook.id)) continue;
      list.add(lorebook.id);
      changed = true;
      debugPrint(
        '[lorebook_provider] activation_synced lorebook=${lorebook.id} '
        'scope=$scope target=$targetId ids=$list',
      );
    }
    if (!changed) return;

    final updated = current.copyWith(character: charMap, chat: chatMap);
    ref.read(lorebookActivationsProvider.notifier).state = updated;
    final prefs = ref.read(sharedPreferencesProvider).value;
    await saveLorebookActivations(updated, prefs);
  }

  Future<void> deleteLorebook(String id) async {
    final repo = ref.read(lorebookRepoProvider);
    await repo.delete(id);
    await ref.read(embeddingRepoProvider).deleteBySourceId(id);
    // Drop folder membership so folders don't keep a dangling member.
    await ref
        .read(folderRepoProvider)
        .deleteMembersForMember(FolderDomain.lorebook, id);
    // Note: SyncDeletionTracker is intentionally NOT called for lorebooks.
    // Lorebooks are a singleton type: the entire collection is diffed by hash
    // on push. A per-ID tombstone with key 'lorebooks:<id>' would never match
    // the real manifest entry 'lorebooks:lorebooks' and is therefore dead code.

    final activations = ref.read(lorebookActivationsProvider);
    final charMap = <String, List<String>>{};
    for (final e in activations.character.entries) {
      charMap[e.key] = List<String>.from(e.value);
    }
    final chatMap = <String, List<String>>{};
    for (final e in activations.chat.entries) {
      chatMap[e.key] = List<String>.from(e.value);
    }
    for (final ids in charMap.values) {
      ids.remove(id);
    }
    for (final ids in chatMap.values) {
      ids.remove(id);
    }
    charMap.removeWhere((_, ids) => ids.isEmpty);
    chatMap.removeWhere((_, ids) => ids.isEmpty);
    final cleaned = LorebookActivations(character: charMap, chat: chatMap);
    ref.read(lorebookActivationsProvider.notifier).state = cleaned;
    final prefs = ref.read(sharedPreferencesProvider).value;
    await saveLorebookActivations(cleaned, prefs);

    ref.invalidateSelf();
  }
}
