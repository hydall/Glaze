import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../chat_history/chat_history_provider.dart';
import '../chat_actions_service.dart';

/// A chat's name, or "Session N" when it has none.
String chatSessionTitle(ChatSessionInfo session) {
  final name = session.sessionName?.trim();
  if (name != null && name.isNotEmpty) return name;
  return 'session_name'.tr(
    namedArgs: {'id': (session.sessionIndex + 1).toString()},
  );
}

/// The actions of one of [charId]'s chats: export, rename, delete.
void showChatSessionActions(
  BuildContext context,
  WidgetRef ref, {
  required String charId,
  required ChatSessionInfo session,
}) {
  GlazeBottomSheet.show<String>(
    context,
    title: 'Session',
    items: [
      BottomSheetItem(
        icon: Icons.upload_file,
        label: 'action_export_chat'.tr(),
        onTap: () => Navigator.of(context, rootNavigator: true).pop('export'),
      ),
      BottomSheetItem(
        icon: Icons.drive_file_rename_outline,
        label: 'action_rename'.tr(),
        onTap: () => Navigator.of(context, rootNavigator: true).pop('rename'),
      ),
      BottomSheetItem(
        icon: Icons.delete_outline,
        label: 'action_delete'.tr(),
        isDestructive: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop('delete'),
      ),
    ],
  ).then((result) async {
    if (!context.mounted) return;
    switch (result) {
      case 'export':
        await ref
            .read(chatActionsServiceProvider)
            .exportSessionUI(
              context,
              charId: charId,
              sessionId: session.sessionId,
            );
      case 'rename':
        _showRenameDialog(context, ref, session);
      case 'delete':
        _confirmDelete(context, ref, session);
    }
  });
}

void _showRenameDialog(
  BuildContext context,
  WidgetRef ref,
  ChatSessionInfo session,
) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'Rename Session',
    input: BottomSheetInput(
      placeholder: 'Session name',
      value: chatSessionTitle(session),
      confirmLabel: 'action_rename'.tr(),
      onConfirm: (val) {
        Navigator.of(context, rootNavigator: true).pop();
        if (val.trim().isEmpty) return;
        ref
            .read(chatHistoryProvider.notifier)
            .renameSession(session.sessionId, val.trim());
      },
    ),
  );
}

void _confirmDelete(
  BuildContext context,
  WidgetRef ref,
  ChatSessionInfo session,
) {
  // Deleting a chat is not undoable, so it confirms — the same sheet the
  // chat list uses. The drawer used to delete on the first tap.
  GlazeBottomSheet.show<void>(
    context,
    title: 'action_delete_session'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.delete_outline,
      description:
          '${'action_delete_session'.tr()} — ${chatSessionTitle(session)}? '
          '${'chat_clear_confirm'.tr()}',
    ),
    items: [
      BottomSheetItem(
        label: 'btn_delete'.tr(),
        isDestructive: true,
        centered: true,
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          // `deleteSession` rebinds the chat provider itself, so the open
          // chat can never be left pointing at the row that just went away.
          ref
              .read(chatHistoryProvider.notifier)
              .deleteSession(session.sessionId);
        },
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}
