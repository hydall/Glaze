import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/chat_import_export.dart';
import '../../core/state/chat_session_ops_provider.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../chat/chat_actions_service.dart';
import '../chat_history/chat_history_provider.dart';

/// The most recent chat, the one heading the session list, or the first one
/// when there is none yet.
///
/// Like [newChatRoute], it reads the sessions afresh: the list on screen can be
/// a moment behind a delete or an import.
Future<String> resumeChatRoute(WidgetRef ref, String charId) async {
  final sessions = await ref
      .read(chatSessionOpsProvider.notifier)
      .getSessionMetadataByCharacter(charId);
  if (sessions.isEmpty) return '/chat/$charId';
  final last = sessions.reduce(
    (a, b) =>
        sessionPreviewAndTime(b).time > sessionPreviewAndTime(a).time ? b : a,
  );
  return sessionChatRoute(charId, last.sessionIndex);
}

/// A separate chat. `?new=1` asks the chat screen to *add* a session; a
/// character with none yet gets its first one from the plain route.
Future<String> newChatRoute(WidgetRef ref, String charId) async {
  final sessions = await ref
      .read(chatSessionOpsProvider.notifier)
      .getSessionMetadataByCharacter(charId);
  return sessions.isEmpty ? '/chat/$charId' : '/chat/$charId?new=1';
}

String sessionChatRoute(String charId, int sessionIndex) =>
    '/chat/$charId?session=$sessionIndex';

/// Asks for a chat file and imports it. Null when nothing was imported.
Future<String?> importChatRoute(
  BuildContext context,
  WidgetRef ref,
  String charId,
) async {
  final service = ref.read(chatActionsServiceProvider);
  final result = await FilePicker.pickFiles(
    type: Platform.isIOS ? FileType.any : FileType.custom,
    allowedExtensions: Platform.isIOS ? null : ['jsonl', 'json'],
    allowMultiple: false,
    withData: false,
  );
  final file = result?.files.firstOrNull;
  if (file == null) return null;
  try {
    final ChatImportSaveResult saved;
    if (file.bytes != null) {
      saved = await service.importChatFromResult(
        charId,
        importChatFromJsonlString(utf8.decode(file.bytes!)),
      );
    } else if (file.path != null) {
      saved = await service.importChat(charId, file.path!);
    } else {
      return null;
    }
    if (!context.mounted) return null;
    GlazeToast.show(
      context,
      saved.count == 0 ? 'no_results'.tr() : 'import_success'.tr(),
    );
    final index = saved.sessionIndex;
    return saved.count > 0 && index != null
        ? sessionChatRoute(charId, index)
        : null;
  } catch (e) {
    if (context.mounted) {
      GlazeErrorDialog.show(
        context,
        e,
        prefix: '${'settings_err_failed'.tr()} ',
      );
    }
    return null;
  }
}
