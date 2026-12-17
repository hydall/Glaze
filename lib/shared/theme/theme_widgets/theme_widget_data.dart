import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_provider.dart';
import '../../../features/chat_history/chat_history_provider.dart';

/// The user's library as a theme's widgets see it (`data.characters`,
/// `data.chats`). Read-only, ids and plain values only: a widget acts on an
/// item by firing an event with its id (theme_widget_view.dart).
///
/// - `characters`: `id`, `name`, `creator`, `tags` (list), `fav`,
///   `updatedAt` (ms). Hidden characters are left out.
/// - `chats`: newest first; `sessionId`, `characterId`, `characterName`,
///   `name` (the session's own, may be empty), `preview` (the last message,
///   at most 200 characters), `time` (ms), `messages`, `index`.
final themeWidgetLibraryDataProvider = Provider<DynamicMap>((ref) {
  final characters = ref.watch(charactersProvider).value ?? const [];
  final chats = ref.watch(chatHistoryProvider).value ?? const [];
  return <String, Object>{
    'characters': <Object>[
      for (final c in characters)
        if (!c.hidden)
          <String, Object>{
            'id': c.id,
            'name': c.displayName?.trim().isNotEmpty == true
                ? c.displayName!.trim()
                : c.name,
            'creator': c.creator ?? '',
            'tags': <Object>[...c.tags],
            'fav': c.fav,
            'updatedAt': c.updatedAt,
          },
    ],
    'chats': <Object>[
      for (final s in chats)
        <String, Object>{
          'sessionId': s.sessionId,
          'characterId': s.characterId,
          'characterName': s.characterName,
          'name': s.sessionName ?? '',
          'preview': s.lastMessage.length > 200
              ? s.lastMessage.substring(0, 200)
              : s.lastMessage,
          'time': s.lastMessageTime,
          'messages': s.messageCount,
          'index': s.sessionIndex,
        },
    ],
  };
});

/// The theme's colours, as `data.theme`: ARGB ints rfw reads as colours,
/// and `dark`.
DynamicMap themeWidgetColors(ThemeData theme) {
  final cs = theme.colorScheme;
  int c(Color color) => color.toARGB32();
  return <String, Object>{
    'dark': theme.brightness == Brightness.dark,
    'accent': c(cs.primary),
    'onAccent': c(cs.onPrimary),
    'background': c(theme.scaffoldBackgroundColor),
    'surface': c(cs.surface),
    'surfaceHigh': c(cs.surfaceContainerHigh),
    'text': c(cs.onSurface),
    'textMuted': c(cs.onSurfaceVariant),
    'border': c(cs.outlineVariant),
    'error': c(cs.error),
  };
}

/// Where the widget is drawn, as `data.route`: `path` (the route pattern,
/// `/chat/:charId`), `location`, `params` and `query`.
DynamicMap themeWidgetRoute(BuildContext context) {
  final GoRouterState state;
  try {
    state = GoRouterState.of(context);
  } on GoError {
    return const <String, Object>{};
  }
  return <String, Object>{
    'path': state.fullPath ?? '',
    'location': state.uri.toString(),
    'params': <String, Object>{...state.pathParameters},
    'query': <String, Object>{...state.uri.queryParameters},
  };
}

/// The screen, as `data.screen`: `width`, `height`, `wide` (tablet or
/// desktop width).
DynamicMap themeWidgetScreen(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return <String, Object>{
    'width': size.width,
    'height': size.height,
    'wide': size.width >= 840,
  };
}
