import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/models/lorebook.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';

/// What the entry menus can do. The editor owns the entries and passes the
/// work in; these sheets only lay the choices out.
class LorebookEntryMenuActions {
  final VoidCallback? onEdit;
  final void Function(bool enabled) onSetEnabled;
  final void Function(bool on) onSetVectorSearch;
  final VoidCallback onIndex;
  final VoidCallback onDeleteIndex;
  final VoidCallback? onMatchGlobal;
  final VoidCallback onDelete;

  const LorebookEntryMenuActions({
    this.onEdit,
    required this.onSetEnabled,
    required this.onSetVectorSearch,
    required this.onIndex,
    required this.onDeleteIndex,
    this.onMatchGlobal,
    required this.onDelete,
  });
}

void _run(BuildContext context, VoidCallback action) {
  Navigator.of(context, rootNavigator: true).pop();
  action();
}

/// The ⋮ menu of one entry: edit, its vector search and index, delete.
/// [vectors] false (embeddings not set up, or the book's vector search off)
/// leaves the vector items out. [indexed] says whether the entry has an index
/// row to delete.
void showLorebookEntryMenu(
  BuildContext context, {
  required LorebookEntry entry,
  required bool vectors,
  required bool indexable,
  required bool indexed,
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
      // Constant entries are always in, so they never search by meaning.
      if (vectors && !entry.constant)
        BottomSheetItem(
          label: entry.vectorSearch
              ? 'lorebook_entry_vector_off'.tr()
              : 'lorebook_entry_vector_on'.tr(),
          icon: entry.vectorSearch ? Icons.hub_outlined : Icons.hub_rounded,
          onTap: () => _run(
            context,
            () => actions.onSetVectorSearch(!entry.vectorSearch),
          ),
        ),
      if (vectors && indexable)
        BottomSheetItem(
          label: 'btn_index_entry'.tr(),
          icon: Icons.sync_rounded,
          onTap: () => _run(context, actions.onIndex),
        ),
      if (vectors && indexed)
        BottomSheetItem(
          label: 'lorebook_entry_delete_index'.tr(),
          icon: Icons.layers_clear_outlined,
          onTap: () => _run(context, actions.onDeleteIndex),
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
/// bar's own button, so it is not repeated here. [vectors] false leaves the
/// vector items out.
void showLorebookEntriesSelectionMenu(
  BuildContext context, {
  required int count,
  required bool vectors,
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
      if (vectors) ...[
        BottomSheetItem(
          label: 'lorebook_entry_vector_on'.tr(),
          icon: Icons.hub_rounded,
          onTap: () => _run(context, () => actions.onSetVectorSearch(true)),
        ),
        BottomSheetItem(
          label: 'lorebook_entry_vector_off'.tr(),
          icon: Icons.hub_outlined,
          onTap: () => _run(context, () => actions.onSetVectorSearch(false)),
        ),
        BottomSheetItem(
          label: 'lorebook_action_index'.tr(),
          icon: Icons.sync_rounded,
          onTap: () => _run(context, actions.onIndex),
        ),
        BottomSheetItem(
          label: 'action_delete_indexes'.tr(),
          icon: Icons.layers_clear_outlined,
          onTap: () => _run(context, actions.onDeleteIndex),
        ),
      ],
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
