import 'dart:typed_data';

import '../models/character.dart';
import '../models/lorebook.dart';
import '../utils/time_helpers.dart';
import 'character_book_converter.dart';
import 'character_importer.dart';

typedef SaveCharacterAvatarBytes =
    Future<String> Function(String characterId, Uint8List bytes);
typedef MutateStoredCharacter =
    Future<Character?> Function(
      String characterId,
      Character Function(Character latest) mutate,
    );
typedef LoadAllLorebooks = Future<List<Lorebook>> Function();
typedef SaveUpdatedLorebook = Future<void> Function(Lorebook lorebook);
typedef AddUpdatedGalleryImage =
    Future<void> Function(String characterId, GalleryImageData image);

class CharacterCardUpdateResult {
  final Character character;
  final bool avatarUpdated;
  final Lorebook? lorebook;
  final int galleryImageCount;

  const CharacterCardUpdateResult({
    required this.character,
    required this.avatarUpdated,
    this.lorebook,
    this.galleryImageCount = 0,
  });
}

/// Overwrites card content fields on [existing] from [incoming] while keeping
/// the character's identity, local organization metadata, and avatar (unless
/// [newAvatarPath] is supplied).
Character mergeUpdatedCharacter(
  Character existing,
  Character incoming, {
  String? newAvatarPath,
  int? updatedAt,
}) {
  final mergedExtensions = <String, dynamic>{...incoming.extensions};
  if (existing.extensions.containsKey('catalogUrl') &&
      !mergedExtensions.containsKey('catalogUrl')) {
    mergedExtensions['catalogUrl'] = existing.extensions['catalogUrl'];
  }

  return existing.copyWith(
    name: incoming.name,
    avatarPath: newAvatarPath ?? existing.avatarPath,
    description: incoming.description,
    personality: incoming.personality,
    scenario: incoming.scenario,
    appearance: incoming.appearance,
    firstMes: incoming.firstMes,
    mesExample: incoming.mesExample,
    systemPrompt: incoming.systemPrompt,
    postHistoryInstructions: incoming.postHistoryInstructions,
    creator: incoming.creator,
    creatorNotes: incoming.creatorNotes,
    tags: incoming.tags,
    alternateGreetings: incoming.alternateGreetings,
    extensions: mergedExtensions,
    characterVersion: incoming.characterVersion,
    depthPrompt: incoming.depthPrompt,
    depthPromptDepth: incoming.depthPromptDepth,
    depthPromptRole: incoming.depthPromptRole,
    world: incoming.world,
    macroName: incoming.macroName,
    updatedAt: updatedAt ?? currentTimestampSeconds(),
  );
}

/// Replaces an existing embedded character book in-place (preserving its id and
/// activation state) when one already exists for [characterId]; otherwise
/// returns [converted] as a new character-scoped lorebook.
Lorebook mergeEmbeddedLorebook({
  required Lorebook converted,
  required List<Lorebook> existingLorebooks,
  required String characterId,
}) {
  final prefix = 'charbook_${characterId}_';
  final existing = existingLorebooks
      .where((book) => book.id.startsWith(prefix))
      .firstOrNull;
  if (existing == null) return converted;
  return existing.copyWith(
    name: converted.name,
    entries: converted.entries,
    settings: converted.settings,
  );
}

class CharacterCardUpdater {
  final SaveCharacterAvatarBytes saveAvatarBytes;
  final MutateStoredCharacter mutateCharacter;
  final LoadAllLorebooks loadLorebooks;
  final SaveUpdatedLorebook saveLorebook;
  final AddUpdatedGalleryImage addGalleryImage;
  final Lorebook Function(Map<String, dynamic> data, String characterId)
  bookConverter;

  const CharacterCardUpdater({
    required this.saveAvatarBytes,
    required this.mutateCharacter,
    required this.loadLorebooks,
    required this.saveLorebook,
    required this.addGalleryImage,
    this.bookConverter = convertCharacterBook,
  });

  Future<CharacterCardUpdateResult> apply({
    required Character existing,
    required ParsedCharacterCard parsed,
  }) async {
    final newAvatarPath = parsed.avatarBytes != null
        ? await saveAvatarBytes(existing.id, parsed.avatarBytes!)
        : null;

    final updated = await mutateCharacter(
      existing.id,
      (latest) => mergeUpdatedCharacter(
        latest,
        parsed.character,
        newAvatarPath: newAvatarPath,
      ),
    );
    if (updated == null) {
      throw StateError('Character not found: ${existing.id}');
    }

    Lorebook? updatedLorebook;
    final characterBookData = parsed.characterBookData;
    if (characterBookData != null) {
      final existingBooks = await loadLorebooks();
      final converted = bookConverter(characterBookData, existing.id);
      updatedLorebook = mergeEmbeddedLorebook(
        converted: converted,
        existingLorebooks: existingBooks,
        characterId: existing.id,
      );
      await saveLorebook(updatedLorebook);
    }

    var galleryCount = 0;
    for (final image in parsed.galleryImages ?? const <GalleryImageData>[]) {
      await addGalleryImage(existing.id, image);
      galleryCount++;
    }

    return CharacterCardUpdateResult(
      character: updated,
      avatarUpdated: newAvatarPath != null,
      lorebook: updatedLorebook,
      galleryImageCount: galleryCount,
    );
  }
}
