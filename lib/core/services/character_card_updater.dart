import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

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
typedef ReadGalleryFile = Future<Uint8List?> Function(String path);

Future<Uint8List?> _readGalleryFile(String path) async {
  try {
    return await File(path).readAsBytes();
  } on FileSystemException {
    return null;
  }
}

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

/// Extension keys kept from the local character when the file has none.
const _keepWhenMissingExtensionKeys = {'catalogUrl', 'ExtBlocks', 'world'};

/// Extension keys that hold local runtime state; the file never overrides them.
const _localStateExtensionKeys = {'glaze_variables'};

/// Overwrites card content fields on [existing] from [incoming] while keeping
/// the character's identity, local organization metadata, and avatar (unless
/// [newAvatarPath] is supplied).
///
/// The file's extensions replace the card's own (depth prompt, talkativeness…)
/// so a key the new card dropped does not linger. Keys that hold local state
/// survive: character-scoped variables always keep the local value, and the
/// catalog link, card blocks, and linked world lorebook are kept when the file
/// carries none — a card without `extensions.world` must not silently unlink a
/// lorebook the user attached.
Character mergeUpdatedCharacter(
  Character existing,
  Character incoming, {
  String? newAvatarPath,
  int? updatedAt,
}) {
  final mergedExtensions = <String, dynamic>{...incoming.extensions};
  for (final key in _keepWhenMissingExtensionKeys) {
    if (existing.extensions.containsKey(key) &&
        !mergedExtensions.containsKey(key)) {
      mergedExtensions[key] = existing.extensions[key];
    }
  }
  for (final key in _localStateExtensionKeys) {
    if (existing.extensions.containsKey(key)) {
      mergedExtensions[key] = existing.extensions[key];
    } else {
      mergedExtensions.remove(key);
    }
  }
  final incomingWorld = incoming.world?.trim();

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
    world: incomingWorld == null || incomingWorld.isEmpty
        ? existing.world
        : incoming.world,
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
  final ReadGalleryFile readGalleryFile;
  final Lorebook Function(Map<String, dynamic> data, String characterId)
  bookConverter;

  const CharacterCardUpdater({
    required this.saveAvatarBytes,
    required this.mutateCharacter,
    required this.loadLorebooks,
    required this.saveLorebook,
    required this.addGalleryImage,
    this.readGalleryFile = _readGalleryFile,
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

    // Updating from the same file twice must not duplicate the gallery: an
    // image whose bytes already exist in the character's gallery is skipped.
    var galleryCount = 0;
    final incomingImages = parsed.galleryImages ?? const <GalleryImageData>[];
    if (incomingImages.isNotEmpty) {
      final known = await _galleryDigests(updated);
      for (final image in incomingImages) {
        if (!known.add(sha256.convert(image.bytes).toString())) continue;
        await addGalleryImage(existing.id, image);
        galleryCount++;
      }
    }

    return CharacterCardUpdateResult(
      character: updated,
      avatarUpdated: newAvatarPath != null,
      lorebook: updatedLorebook,
      galleryImageCount: galleryCount,
    );
  }

  Future<Set<String>> _galleryDigests(Character character) async {
    final digests = <String>{};
    for (final entry in character.gallery) {
      final bytes = await readGalleryFile(entry.imagePath);
      if (bytes != null) digests.add(sha256.convert(bytes).toString());
    }
    return digests;
  }
}
