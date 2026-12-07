import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/character.dart';
import '../../core/services/character_importer.dart';
import '../../core/state/character_provider.dart';
import '../../core/state/db_provider.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_toast.dart';
import 'character_import_persistence_provider.dart';

/// Prompts the user to pick a character card file (`.png`, `.json`, `.charx`,
/// `.zip`), shows a confirmation sheet describing what will be replaced, and
/// applies the update to [character] in place while keeping existing chats.
///
/// Shared by [CharacterDetailScreen] and [CharacterCard] so both entry points
/// run the exact same update flow.
Future<void> updateCharacterFromFile(
  BuildContext context,
  WidgetRef ref,
  Character character,
) async {
  try {
    final result = await FilePicker.pickFiles(
      type: Platform.isIOS ? FileType.any : FileType.custom,
      allowedExtensions: Platform.isIOS
          ? null
          : ['png', 'json', 'charx', 'zip'],
      allowMultiple: false,
      withData: false,
    );
    if (result == null || result.files.isEmpty || !context.mounted) return;

    final picked = result.files.single;
    final importer = await ref.read(characterImporterProvider.future);
    final ParsedCharacterCard parsed;
    if (picked.path != null) {
      parsed = await importer.parseFromFile(picked.path!);
    } else if (picked.bytes != null) {
      parsed = await importer.parseFromBytes(picked.bytes!, picked.name);
    } else {
      return;
    }
    if (!context.mounted) return;

    final confirmed = await _confirmUpdateFromFile(context, character, parsed);
    if (!confirmed || !context.mounted) return;

    // Taken before the update runs: the card that opened this can leave the
    // list while it does, and its `ref` is unusable after that — but the new
    // avatar still has to replace the cached one.
    final avatarVersion = ref.read(avatarVersionProvider.notifier);
    final updater = await ref.read(characterCardUpdaterProvider.future);
    final updated = await updater.apply(existing: character, parsed: parsed);
    if (updated.avatarUpdated) avatarVersion.state++;
    if (!context.mounted) return;
    GlazeToast.show(context, 'update_from_file_done'.tr());
  } catch (e) {
    if (context.mounted) {
      GlazeErrorDialog.show(
        context,
        e,
        prefix: 'error_update_from_file_failed_prefix'.tr(),
      );
    }
  }
}

Future<bool> _confirmUpdateFromFile(
  BuildContext context,
  Character existing,
  ParsedCharacterCard parsed,
) async {
  final currentName = existing.displayName?.trim().isNotEmpty == true
      ? existing.displayName!.trim()
      : existing.name;
  final incomingName = parsed.character.name;
  final details = <String>[
    if (incomingName.trim().toLowerCase() != existing.name.trim().toLowerCase())
      'update_from_file_name_mismatch'.tr(
        namedArgs: {'incoming': incomingName, 'current': currentName},
      ),
    'update_from_file_confirm_desc'.tr(namedArgs: {'name': incomingName}),
    if (parsed.hasAvatar) 'update_from_file_replaces_avatar'.tr(),
    if (parsed.characterBookData != null)
      'update_from_file_replaces_lorebook'.tr(),
    'update_from_file_keeps_chats'.tr(),
  ];

  final rootNav = Navigator.of(context, rootNavigator: true);
  final confirmed = await GlazeBottomSheet.show<bool>(
    context,
    title: 'action_update_from_file'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.upload_file_rounded,
      description: details.join('\n\n'),
    ),
    items: [
      BottomSheetItem(
        icon: Icons.check_rounded,
        label: 'update_from_file_confirm_action'.tr(),
        onTap: () => rootNav.pop(true),
      ),
      BottomSheetItem(
        icon: Icons.close_rounded,
        label: 'action_cancel'.tr(),
        onTap: () => rootNav.pop(false),
      ),
    ],
  );
  return confirmed == true;
}
