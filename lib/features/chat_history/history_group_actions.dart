import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/character.dart';
import '../../core/state/character_provider.dart';
import '../../core/state/chat_session_ops_provider.dart';
import '../../shared/utils/variant_label.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../character_list/character_editor_screen.dart';
import 'chat_history_provider.dart';

/// The actions of a chat group: a new session (asking which variation when
/// the group has several) or editing the character.
Future<void> showHistoryGroupActions(
  BuildContext context,
  WidgetRef ref,
  ChatSessionInfo info,
) async {
  // The group can span several variations. "Edit character" targets the most
  // recently used one, so name it; "New session" asks instead (see below).
  // Both read the group from the library, not from this group's sessions, so
  // a variation you have not chatted with yet still counts.
  final variants = _groupVariants(ref, info.variantGroupId);
  final spansVariations = variants.length > 1;
  final variantHint = spansVariations
      ? (info.variantName ?? 'variation_original'.tr())
      : info.variantName;
  final rootNav = Navigator.of(context, rootNavigator: true);
  final result = await GlazeBottomSheet.show<String>(
    context,
    title: info.characterName,
    items: [
      BottomSheetItem(
        icon: Icons.add_comment_outlined,
        label: 'action_new_session'.tr(),
        hint: spansVariations ? 'variation_pick_title'.tr() : null,
        onTap: () => rootNav.pop('new'),
      ),
      BottomSheetItem(
        icon: Icons.edit_note_rounded,
        label: 'action_edit_character'.tr(),
        hint: variantHint,
        onTap: () => rootNav.pop('edit'),
      ),
    ],
  );
  if (result == null || !context.mounted) return;
  if (result == 'edit') {
    unawaited(openCharacterEditor(context, info.characterId));
    return;
  }

  // A new session belongs to exactly one variation and can never be moved
  // between them, so when the group has several, ask which one instead of
  // silently taking the most recently used.
  final charId = await _resolveNewSessionCharacter(
    context,
    ref,
    info,
    variants,
  );
  if (charId == null || !context.mounted) return;
  final hasSessions =
      (await ref
              .read(chatSessionOpsProvider.notifier)
              .getSessionMetadataByCharacter(charId))
          .isNotEmpty;
  if (!context.mounted) return;
  context.go(hasSessions ? '/chat/$charId?new=1' : '/chat/$charId');
}

/// The character a new session should be created for: the group's only
/// variation, or the one the user picks. Null when the picker is dismissed.
Future<String?> _resolveNewSessionCharacter(
  BuildContext context,
  WidgetRef ref,
  ChatSessionInfo info,
  List<Character> variants,
) async {
  if (variants.length < 2) return info.characterId;

  final sessionCounts =
      ref.read(characterSessionCountsProvider).value ?? const <String, int>{};
  final rootNav = Navigator.of(context, rootNavigator: true);
  return GlazeBottomSheet.show<String>(
    context,
    title: 'variation_pick_title'.tr(),
    items: [
      for (final variant in variants)
        BottomSheetItem(
          icon: Icons.person_outline_rounded,
          label: variantLabel(variant),
          hint: variantPickerHint(sessionCounts[variant.id] ?? 0),
          onTap: () => rootNav.pop(variant.id),
        ),
    ],
  );
}

/// Every variation of [groupId], cover first.
///
/// Read from the library rather than from this group's sessions, so a
/// variation you have never chatted with — the one most likely to be the
/// point of starting a new session — is offered too.
List<Character> _groupVariants(WidgetRef ref, String groupId) {
  final all = ref.read(charactersProvider).value ?? const <Character>[];
  final revealHidden = ref.read(revealHiddenCharactersProvider);
  return all
      .where(
        (c) =>
            (c.variantGroupId.isEmpty ? c.id : c.variantGroupId) == groupId &&
            (revealHidden || !c.hidden),
      )
      .toList()
    ..sort((a, b) => a.variantOrder.compareTo(b.variantOrder));
}
