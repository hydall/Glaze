import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/models/lorebook.dart';
import 'package:glaze_flutter/core/services/lorebook_updater.dart';

void main() {
  Lorebook makeExisting({
    List<LorebookEntry> entries = const [],
    LorebookSettings? settings,
    String description = 'Local description',
  }) => Lorebook(
    id: 'lb-1',
    name: 'Fantasy World',
    enabled: false,
    activationScope: 'character',
    activationTargetId: 'char-42',
    description: description,
    settings: settings ?? const LorebookSettings(scanDepth: 12),
    entries: entries,
    updatedAt: 1000,
  );

  test(
    'preserves book identity, activation state, and omitted settings/description',
    () {
      final existing = makeExisting(
        entries: const [
          LorebookEntry(id: '0', comment: 'Kingdom', content: 'Old text'),
        ],
      );
      final incoming = const Lorebook(
        id: 'random-import-id',
        name: 'Fantasy World v2',
        enabled: true,
        activationScope: 'global',
        entries: [
          LorebookEntry(id: '0', comment: 'Kingdom', content: 'New text'),
        ],
      );

      final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

      expect(result.lorebook.id, 'lb-1');
      expect(result.lorebook.enabled, isFalse);
      expect(result.lorebook.activationScope, 'character');
      expect(result.lorebook.activationTargetId, 'char-42');
      expect(result.lorebook.name, 'Fantasy World v2');
      expect(result.lorebook.description, 'Local description');
      expect(result.lorebook.settings?.scanDepth, 12);
      expect(result.lorebook.updatedAt, 2000);
      expect(result.lorebook.entries.single.content, 'New text');
    },
  );

  test('replaces settings and description when incoming supplies them', () {
    final existing = makeExisting();
    final incoming = const Lorebook(
      id: 'new',
      name: 'Updated',
      description: 'New description',
      settings: LorebookSettings(scanDepth: 25),
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

    expect(result.lorebook.description, 'New description');
    expect(result.lorebook.settings?.scanDepth, 25);
  });

  test(
    'preserves local enabled toggles for matched entries while keeping incoming state for new entries',
    () {
      final existing = makeExisting(
        entries: const [
          LorebookEntry(
            id: '0',
            comment: 'Alice',
            content: 'Old Alice',
            enabled: false,
          ),
          LorebookEntry(
            id: '1',
            comment: 'Bob',
            content: 'Old Bob',
            enabled: true,
          ),
          LorebookEntry(
            id: '2',
            comment: 'Removed',
            content: 'Gone',
            enabled: false,
          ),
        ],
      );
      final incoming = const Lorebook(
        id: 'imp',
        name: 'Fantasy World',
        entries: [
          LorebookEntry(
            id: '0',
            comment: 'Alice',
            content: 'Updated Alice',
            enabled: true,
          ),
          LorebookEntry(
            id: '1',
            comment: 'Bob',
            content: 'Updated Bob',
            enabled: false,
          ),
          LorebookEntry(
            id: '3',
            comment: 'Charlie',
            content: 'Brand new',
            enabled: false,
          ),
        ],
      );

      final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

      expect(result.matchedCount, 2);
      expect(result.addedCount, 1);
      expect(result.removedCount, 1);
      expect(result.removedEntryIds, {'2'});

      final entries = result.lorebook.entries;
      expect(entries, hasLength(3));
      expect(entries[0].content, 'Updated Alice');
      expect(entries[0].enabled, isFalse); // preserved local off
      expect(entries[1].content, 'Updated Bob');
      expect(entries[1].enabled, isTrue); // preserved local on
      expect(entries[2].comment, 'Charlie');
      expect(entries[2].enabled, isFalse); // brand-new entry uses file value
    },
  );

  test('matches renumbered entries by comment when order changes', () {
    final existing = makeExisting(
      entries: const [
        LorebookEntry(id: '0', comment: 'Alice', enabled: false),
        LorebookEntry(id: '1', comment: 'Bob', enabled: true),
      ],
    );
    // Swapped order with renumbered UIDs (like a fresh Glaze export).
    final incoming = const Lorebook(
      id: 'imp',
      name: 'Fantasy World',
      entries: [
        LorebookEntry(id: '0', comment: 'Bob', enabled: false),
        LorebookEntry(id: '1', comment: 'Alice', enabled: true),
      ],
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

    expect(result.matchedCount, 2);
    expect(result.addedCount, 0);
    expect(result.removedCount, 0);
    expect(result.lorebook.entries[0].comment, 'Bob');
    expect(result.lorebook.entries[0].enabled, isTrue);
    expect(result.lorebook.entries[1].comment, 'Alice');
    expect(result.lorebook.entries[1].enabled, isFalse);
  });

  test('matches renamed entry by stable UID', () {
    final existing = makeExisting(
      entries: const [
        LorebookEntry(id: '42', comment: 'Old Title', enabled: false),
      ],
    );
    final incoming = const Lorebook(
      id: 'imp',
      name: 'Fantasy World',
      entries: [
        LorebookEntry(id: '42', comment: 'Renamed Title', enabled: true),
      ],
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

    expect(result.matchedCount, 1);
    expect(result.lorebook.entries.single.comment, 'Renamed Title');
    expect(result.lorebook.entries.single.enabled, isFalse);
  });

  test('matches unnamed entries by normalized keys when UID changed', () {
    final existing = makeExisting(
      entries: const [
        LorebookEntry(
          id: 'old-id',
          comment: '',
          keys: ['Dragon', 'wyrm'],
          enabled: false,
        ),
      ],
    );
    final incoming = const Lorebook(
      id: 'imp',
      name: 'Fantasy World',
      entries: [
        LorebookEntry(
          id: 'new-id',
          comment: '',
          keys: ['wyrm', 'dragon'],
          enabled: true,
        ),
      ],
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

    expect(result.matchedCount, 1);
    expect(result.removedCount, 0);
    expect(result.removedEntryIds, isEmpty);
    expect(result.lorebook.entries.single.id, 'old-id');
    expect(result.lorebook.entries.single.enabled, isFalse);
  });

  test(
    'overwrites entry enabled states when preserveEntryEnabled is false',
    () {
      final existing = makeExisting(
        entries: const [
          LorebookEntry(id: '0', comment: 'Alice', enabled: false),
        ],
      );
      final incoming = const Lorebook(
        id: 'imp',
        name: 'Fantasy World',
        entries: [LorebookEntry(id: '0', comment: 'Alice', enabled: true)],
      );

      final result = mergeUpdatedLorebook(
        existing,
        incoming,
        preserveEntryEnabled: false,
        updatedAt: 2000,
      );

      expect(result.matchedCount, 1);
      expect(result.lorebook.entries.single.enabled, isTrue);
    },
  );

  test('matches duplicate comments 1-to-1 without double-claiming', () {
    final existing = makeExisting(
      entries: const [LorebookEntry(id: 'a', comment: 'Note', enabled: false)],
    );
    final incoming = const Lorebook(
      id: 'imp',
      name: 'Fantasy World',
      entries: [
        LorebookEntry(id: 'x', comment: 'Note', enabled: true),
        LorebookEntry(id: 'y', comment: 'Note', enabled: true),
      ],
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);

    expect(result.matchedCount, 1);
    expect(result.addedCount, 1);
    expect(result.lorebook.entries[0].enabled, isFalse);
    expect(result.lorebook.entries[1].enabled, isTrue);
  });

  test('matched entries keep their ids when the file renumbers them', () {
    final existing = makeExisting(
      entries: const [
        LorebookEntry(id: '0', comment: 'Alice', content: 'A'),
        LorebookEntry(id: '1', comment: 'Bob', content: 'B'),
      ],
    );
    final incoming = const Lorebook(
      id: 'imp',
      name: 'Fantasy World',
      entries: [
        LorebookEntry(id: '0', comment: 'Bob', content: 'B'),
        LorebookEntry(id: '1', comment: 'Alice', content: 'A2'),
        LorebookEntry(id: '1', comment: 'Charlie', content: 'C'),
      ],
    );

    final result = mergeUpdatedLorebook(existing, incoming, updatedAt: 2000);
    final byComment = {for (final e in result.lorebook.entries) e.comment: e};

    expect(byComment['Alice']!.id, '0');
    expect(byComment['Bob']!.id, '1');
    // A new entry whose file id is taken gets a fresh one.
    expect(byComment['Charlie']!.id, isNot(anyOf('0', '1')));
    expect(result.lorebook.entries.map((e) => e.id).toSet(), hasLength(3));
    expect(result.removedEntryIds, isEmpty);
    expect(result.changedEntryIds, {'0'});
  });
}
