import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/models/lorebook.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';

/// What the entry menus can do. The editor owns the entries and passes the
/// work in; these sheets only lay the choices out.
class LorebookEntryMenuActions {
  final VoidCallback? onEdit;
  final void Function(bool enabled) onSetEnabled;
  final VoidCallback? onMatchGlobal;
  final VoidCallback onDelete;

  const LorebookEntryMenuActions({
    this.onEdit,
    required this.onSetEnabled,
    this.onMatchGlobal,
    required this.onDelete,
  });
}

void _run(BuildContext context, VoidCallback action) {
  Navigator.of(context, rootNavigator: true).pop();
  action();
}

/// The ⋮ menu of one entry: edit, delete.
void showLorebookEntryMenu(
  BuildContext context, {
  required LorebookEntry entry,
  required LorebookEntryMenuActions actions,
}) {
  GlazeBottomSheet.show<void>(
    context,
    title: entry.comment.isNotEmpty ? entry.comment : 'unnamed_entry'.tr(),
    items: [
      if (actions.onEdit case final onEdit?)
        BottomSheetItem(
          label: 'btn_edit'.tr(),
          icon: Icons.edit_outlined,
          onTap: () => _run(context, onEdit),
        ),
      BottomSheetItem(
        label: 'btn_delete'.tr(),
        icon: Icons.delete_outline,
        isDestructive: true,
        onTap: () => _run(context, actions.onDelete),
      ),
    ],
  );
}

/// The bulk-actions menu of the selected entries. Delete is the selection
/// bar's own button, so it is not repeated here.
void showLorebookEntriesSelectionMenu(
  BuildContext context, {
  required int count,
  required LorebookEntryMenuActions actions,
}) {
  GlazeBottomSheet.show<void>(
    context,
    title: '$count ${'selected_count'.tr()}',
    items: [
      BottomSheetItem(
        label: 'lorebook_entries_enable'.tr(),
        icon: Icons.toggle_on_outlined,
        onTap: () => _run(context, () => actions.onSetEnabled(true)),
      ),
      BottomSheetItem(
        label: 'lorebook_entries_disable'.tr(),
        icon: Icons.toggle_off_outlined,
        onTap: () => _run(context, () => actions.onSetEnabled(false)),
      ),
      if (actions.onMatchGlobal case final onMatchGlobal?)
        BottomSheetItem(
          label: 'lorebook_entries_match_global'.tr(),
          icon: Icons.restore,
          onTap: () => _run(context, onMatchGlobal),
        ),
      BottomSheetItem(
        label: 'action_delete'.tr(),
        icon: Icons.delete_rounded,
        isDestructive: true,
        onTap: () => _run(context, actions.onDelete),
      ),
    ],
  );
}
