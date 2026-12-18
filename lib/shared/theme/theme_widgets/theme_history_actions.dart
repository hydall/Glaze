import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../features/chat_history/chat_history_actions.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../../features/chat_history/chat_history_selection_provider.dart';
import '../../../features/chat_history/history_group_actions.dart';

/// What a theme's widget can ask of the chat list, by event name
/// (ThemeCharacterActions hands over what it does not know):
///
/// - `selectChat {id}`: adds the chat to the selection, or takes it out;
///   the first one starts selecting, the last one stops.
/// - `clearChatSelection`: stops selecting.
/// - `chatActions {ids}` (or `{id}`): export, rename or delete the chats.
/// - `groupActions {sessionId}`: a new chat with the chat's character, or
///   editing them.
/// - `refreshChats`: reloads the list (after an error).
class ThemeHistoryActions {
  ThemeHistoryActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  /// Runs [name]; false when it is not one of these.
  bool handle(String name, DynamicMap args) {
    switch (name) {
      case 'selectChat':
        final id = args['id'];
        if (id is String && id.isNotEmpty) {
          ref.read(chatHistorySelectionProvider.notifier).toggle(id);
        }
      case 'clearChatSelection':
        ref.read(chatHistorySelectionProvider.notifier).clear();
      case 'chatActions':
        final raw = args['ids'];
        final ids = <String>{
          if (raw is List)
            for (final id in raw)
              if (id is String) id,
          if (args['id'] case final String id) id,
        };
        final sessions = [
          for (final s
              in ref.read(chatHistoryProvider).value ??
                  const <ChatSessionInfo>[])
            if (ids.contains(s.sessionId)) s,
        ];
        if (sessions.isNotEmpty) showChatSessionActions(context, ref, sessions);
      case 'groupActions':
        final id = args['sessionId'];
        final info =
            (ref.read(chatHistoryProvider).value ?? const <ChatSessionInfo>[])
                .where((s) => s.sessionId == id)
                .firstOrNull;
        if (info != null) showHistoryGroupActions(context, ref, info);
      case 'refreshChats':
        ref.invalidate(chatHistoryProvider);
      default:
        return false;
    }
    return true;
  }
}
