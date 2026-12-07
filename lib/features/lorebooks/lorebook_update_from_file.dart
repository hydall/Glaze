import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/import/st_lorebook_importer.dart';
import '../../core/models/lorebook.dart';
import '../../core/services/lorebook_updater.dart';
import '../../core/state/db_provider.dart';
import '../../core/state/lorebook_provider.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../../shared/widgets/menu_group.dart';

/// Picks a lorebook JSON file, asks the user to confirm (with an option to keep
/// local entry enabled/disabled toggles), and updates [existing] in place.
///
/// Returns the updated [Lorebook] when applied, or `null` if cancelled or failed.
Future<Lorebook?> updateLorebookFromFile(
  BuildContext context,
  WidgetRef ref,
  Lorebook existing,
) async {
  try {
    final result = await FilePicker.pickFiles(
      type: Platform.isIOS ? FileType.any : FileType.custom,
      allowedExtensions: Platform.isIOS ? null : ['json'],
      dialogTitle: 'action_update_from_file'.tr(),
      allowMultiple: false,
      withData: false,
    );
    if (result == null || result.files.isEmpty || !context.mounted) {
      return null;
    }

    final picked = result.files.single;
    final STLorebookImportResult imported;
    final filePath = picked.path;
    final bytes = picked.bytes;
    if (filePath != null && filePath.isNotEmpty) {
      imported = await importSTLorebookFromFile(
        filePath,
        // A file without a name of its own keeps the book's name rather
        // than taking the file's.
        nameOverride: existing.name,
      );
    } else if (bytes != null && bytes.isNotEmpty) {
      imported = importSTLorebook(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
        nameOverride: existing.name,
      );
    } else {
      return null;
    }
    if (!context.mounted) return null;

    final preview = mergeUpdatedLorebook(existing, imported.lorebook);
    final choice = await _confirmUpdateLorebook(
      context,
      existing: existing,
      incoming: imported.lorebook,
      preview: preview,
    );
    if (choice == null || !context.mounted) return null;

    final merged = mergeUpdatedLorebook(
      existing,
      imported.lorebook,
      preserveEntryEnabled: choice.preserveEntryEnabled,
    );

    // Removed entries lose their embeddings; kept entries whose text changed
    // lose theirs too, so they are indexed again instead of being found by
    // the old text.
    final staleEntryIds = {
      ...merged.removedEntryIds,
      ...merged.changedEntryIds,
    };
    if (staleEntryIds.isNotEmpty) {
      await ref
          .read(embeddingRepoProvider)
          .deleteBySourceAndEntryIds(
            'lorebook_entry',
            existing.id,
            staleEntryIds.map((entryId) => '${existing.id}_$entryId'),
          );
    }

    // Saved after the embeddings are gone: a failure in between leaves entries
    // waiting to be indexed again, never a vector describing text that is no
    // longer there.
    await ref.read(lorebooksProvider.notifier).updateLorebook(merged.lorebook);

    if (context.mounted) {
      GlazeToast.show(context, 'lorebook_update_from_file_done'.tr());
    }
    return merged.lorebook;
  } catch (e) {
    if (context.mounted) {
      GlazeErrorDialog.show(
        context,
        e,
        prefix: 'error_update_from_file_failed_prefix'.tr(),
      );
    }
    return null;
  }
}

Future<({bool preserveEntryEnabled})?> _confirmUpdateLorebook(
  BuildContext context, {
  required Lorebook existing,
  required Lorebook incoming,
  required LorebookMergeResult preview,
}) async {
  final incomingName = incoming.name.trim().isNotEmpty
      ? incoming.name.trim()
      : existing.name;
  final details = <String>[
    if (incomingName.toLowerCase() != existing.name.trim().toLowerCase())
      'lorebook_update_from_file_name_mismatch'.tr(
        namedArgs: {'incoming': incomingName, 'current': existing.name},
      ),
    'lorebook_update_from_file_confirm_desc'.tr(
      namedArgs: {
        'name': incomingName,
        'count': incoming.entries.length.toString(),
      },
    ),
    'lorebook_update_from_file_diff_summary'.tr(
      namedArgs: {
        'matched': preview.matchedCount.toString(),
        'added': preview.addedCount.toString(),
        'removed': preview.removedCount.toString(),
      },
    ),
    'lorebook_update_from_file_keeps_meta'.tr(),
  ];

  var preserveEntryEnabled = true;
  final rootNav = Navigator.of(context, rootNavigator: true);

  return GlazeBottomSheet.show<({bool preserveEntryEnabled})>(
    context,
    title: 'action_update_from_file'.tr(),
    child: StatefulBuilder(
      builder: (context, setModalState) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              children: [
                Icon(
                  Icons.upload_file_rounded,
                  size: 64,
                  color: context.cs.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 16),
                Text(
                  details.join('\n\n'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: context.cs.onSurface,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          if (preview.matchedCount > 0) ...[
            MenuGroup(
              items: [
                MenuSwitchItem(
                  label: 'lorebook_update_keep_toggles'.tr(),
                  description: 'lorebook_update_keep_toggles_desc'.tr(
                    namedArgs: {'count': preview.matchedCount.toString()},
                  ),
                  value: preserveEntryEnabled,
                  onChanged: (v) =>
                      setModalState(() => preserveEntryEnabled = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    ),
    items: [
      BottomSheetItem(
        icon: Icons.check_rounded,
        label: 'lorebook_update_from_file_confirm_action'.tr(),
        onTap: () => rootNav.pop((preserveEntryEnabled: preserveEntryEnabled)),
      ),
      BottomSheetItem(
        icon: Icons.close_rounded,
        label: 'action_cancel'.tr(),
        onTap: () => rootNav.pop(null),
      ),
    ],
  );
}
