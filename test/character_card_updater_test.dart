import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/gallery_entry.dart';
import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/services/character_card_updater.dart';
import 'package:glaze_flutter/core/services/character_importer.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';

void main() {
  Character makeExisting() => const Character(
    id: 'char-1',
    name: 'Alice',
    displayName: 'My Alice',
    avatarPath: 'avatars/char-1.png',
    description: 'Old description',
    personality: 'Old personality',
    scenario: 'Old scenario',
    firstMes: 'Old greeting',
    tags: ['old'],
    createdAt: 1000,
    updatedAt: 1000,
    currentSessionIndex: 3,
    fav: true,
    color: '#ff0000',
    variantGroupId: 'group-1',
    variantName: 'Original',
    variantOrder: 1,
    hidden: true,
    extensions: {'catalogUrl': 'https://example.com/alice'},
  );

  Character makeIncoming() => const Character(
    id: 'random-new-id',
    name: 'Alice v2',
    description: 'New description',
    personality: 'New personality',
    scenario: 'New scenario',
    firstMes: 'New greeting',
    tags: ['updated', 'fantasy'],
    alternateGreetings: ['Alt 1'],
    characterVersion: '2',
    extensions: {'customKey': 'value'},
  );

  test(
    'mergeUpdatedCharacter overwrites card content while preserving identity and local metadata',
    () {
      final merged = mergeUpdatedCharacter(
        makeExisting(),
        makeIncoming(),
        updatedAt: 2000,
      );

      expect(merged.id, 'char-1');
      expect(merged.displayName, 'My Alice');
      expect(merged.avatarPath, 'avatars/char-1.png');
      expect(merged.createdAt, 1000);
      expect(merged.updatedAt, 2000);
      expect(merged.currentSessionIndex, 3);
      expect(merged.fav, isTrue);
      expect(merged.color, '#ff0000');
      expect(merged.variantGroupId, 'group-1');
      expect(merged.variantName, 'Original');
      expect(merged.variantOrder, 1);
      expect(merged.hidden, isTrue);
      expect(merged.extensions['catalogUrl'], 'https://example.com/alice');
      expect(merged.extensions['customKey'], 'value');

      expect(merged.name, 'Alice v2');
      expect(merged.description, 'New description');
      expect(merged.personality, 'New personality');
      expect(merged.scenario, 'New scenario');
      expect(merged.firstMes, 'New greeting');
      expect(merged.tags, ['updated', 'fantasy']);
      expect(merged.alternateGreetings, ['Alt 1']);
      expect(merged.characterVersion, '2');
    },
  );

  test(
    'updater replaces avatar and embedded lorebook in place when incoming provides them',
    () async {
      final existing = makeExisting();
      final existingBook = const Lorebook(
        id: 'charbook_char-1_12345',
        name: 'Old Book',
        enabled: true,
        activationScope: 'character',
        activationTargetId: 'char-1',
        entries: [LorebookEntry(id: 'e1', content: 'Old lore')],
      );
      final savedBooks = <Lorebook>[];
      final savedGallery = <String>[];
      var stored = existing;

      final updater = CharacterCardUpdater(
        saveAvatarBytes: (charId, bytes) async => 'avatars/$charId-new.png',
        mutateCharacter: (charId, mutate) async {
          expect(charId, 'char-1');
          stored = mutate(stored);
          return stored;
        },
        loadLorebooks: () async => [existingBook],
        saveLorebook: (book) async => savedBooks.add(book),
        addGalleryImage: (charId, image) async =>
            savedGallery.add('$charId:${image.label}'),
      );

      final result = await updater.apply(
        existing: existing,
        parsed: ParsedCharacterCard(
          character: makeIncoming(),
          avatarBytes: Uint8List.fromList([1, 2, 3]),
          characterBookData: {
            'name': 'New Book',
            'entries': [
              {
                'id': 'n1',
                'keys': ['sword'],
                'content': 'New lore',
              },
            ],
          },
          galleryImages: [
            GalleryImageData(
              label: 'pose1',
              bytes: Uint8List.fromList([9, 8]),
              ext: 'png',
            ),
          ],
        ),
      );

      expect(result.avatarUpdated, isTrue);
      expect(result.character.avatarPath, 'avatars/char-1-new.png');
      expect(result.character.id, 'char-1');
      expect(savedBooks, hasLength(1));
      expect(savedBooks.single.id, 'charbook_char-1_12345');
      expect(savedBooks.single.enabled, isTrue);
      expect(savedBooks.single.name, 'New Book');
      expect(savedBooks.single.entries.single.content, 'New lore');
      expect(savedGallery, ['char-1:pose1']);
    },
  );

  test(
    'updater keeps existing avatar and embedded lorebook when incoming file omits them',
    () async {
      final existing = makeExisting();
      var savedBookCalls = 0;
      var savedAvatarCalls = 0;
      var stored = existing;

      final updater = CharacterCardUpdater(
        saveAvatarBytes: (_, _) async {
          savedAvatarCalls++;
          return 'unused.png';
        },
        mutateCharacter: (_, mutate) async {
          stored = mutate(stored);
          return stored;
        },
        loadLorebooks: () async => const [
          Lorebook(
            id: 'charbook_char-1_12345',
            name: 'Keep Me',
            activationScope: 'character',
            activationTargetId: 'char-1',
          ),
        ],
        saveLorebook: (_) async => savedBookCalls++,
        addGalleryImage: (_, _) async {},
      );

      final result = await updater.apply(
        existing: existing,
        parsed: ParsedCharacterCard(character: makeIncoming()),
      );

      expect(result.avatarUpdated, isFalse);
      expect(result.character.avatarPath, 'avatars/char-1.png');
      expect(savedAvatarCalls, 0);
      expect(savedBookCalls, 0);
      expect(result.lorebook, isNull);
    },
  );

  test(
    'parseFromBytes treats SillyTavern JSON avatar "none" as no avatar',
    () async {
      final importer = CharacterImporter(ImageStorageService('/tmp'));
      final jsonBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'spec': 'chara_card_v2',
            'data': {'name': 'Alice', 'avatar': 'none'},
          }),
        ),
      );

      final parsed = await importer.parseFromBytes(jsonBytes, 'alice.json');

      expect(parsed.hasAvatar, isFalse);
      expect(parsed.avatarBytes, isNull);
    },
  );

  test(
    'mergeUpdatedCharacter keeps local state but drops card keys the file no longer has',
    () {
      final existing = makeExisting().copyWith(
        world: 'My World',
        extensions: {
          'catalogUrl': 'https://example.com/alice',
          'world': 'My World',
          'glaze_variables': {'mood': 'happy'},
          'depth_prompt': {'prompt': 'old', 'depth': 4, 'role': 'system'},
        },
      );
      final incoming = makeIncoming().copyWith(
        extensions: {
          'glaze_variables': {'mood': 'from file'},
        },
      );

      final merged = mergeUpdatedCharacter(existing, incoming);

      expect(merged.world, 'My World');
      expect(merged.extensions['world'], 'My World');
      expect(merged.extensions['catalogUrl'], 'https://example.com/alice');
      expect(merged.extensions['glaze_variables'], {'mood': 'happy'});
      expect(merged.extensions.containsKey('depth_prompt'), isFalse);
    },
  );

  test(
    'mergeUpdatedCharacter takes the world lorebook from the file when set',
    () {
      final existing = makeExisting().copyWith(world: 'Old World');
      final incoming = makeIncoming().copyWith(
        world: 'New World',
        extensions: {'world': 'New World'},
      );

      final merged = mergeUpdatedCharacter(existing, incoming);

      expect(merged.world, 'New World');
      expect(merged.extensions['world'], 'New World');
    },
  );

  test('updater skips gallery images the character already has', () async {
    final existing = makeExisting().copyWith(
      gallery: const [
        GalleryEntry(
          id: 'gal_1',
          characterId: 'char-1',
          imagePath: 'gallery/char-1/gal_1.png',
        ),
      ],
    );
    var stored = existing;
    final added = <String>[];

    final updater = CharacterCardUpdater(
      saveAvatarBytes: (_, _) async => 'unused.png',
      mutateCharacter: (_, mutate) async {
        stored = mutate(stored);
        return stored;
      },
      loadLorebooks: () async => const [],
      saveLorebook: (_) async {},
      addGalleryImage: (_, image) async => added.add(image.label),
      readGalleryFile: (path) async => path == 'gallery/char-1/gal_1.png'
          ? Uint8List.fromList([1, 2])
          : null,
    );

    final result = await updater.apply(
      existing: existing,
      parsed: ParsedCharacterCard(
        character: makeIncoming(),
        galleryImages: [
          GalleryImageData(
            label: 'old',
            bytes: Uint8List.fromList([1, 2]),
            ext: 'png',
          ),
          GalleryImageData(
            label: 'new',
            bytes: Uint8List.fromList([3, 4]),
            ext: 'png',
          ),
          GalleryImageData(
            label: 'new-again',
            bytes: Uint8List.fromList([3, 4]),
            ext: 'png',
          ),
        ],
      ),
    );

    expect(added, ['new']);
    expect(result.galleryImageCount, 1);
  });
}
