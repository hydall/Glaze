import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/state/studio_feature_provider.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../../features/personas/persona_list_provider.dart';
import '../../../features/presets/preset_list_provider.dart';

/// The user's library as a theme's widgets see it (`data.characters`,
/// `data.chats`). Read-only, ids and plain values only: a widget acts on an
/// item by firing an event with its id (theme_widget_view.dart).
///
/// - `characters`: `id`, `name`, `creator`, `tags` (list), `fav`,
///   `updatedAt` (ms). Hidden characters are left out.
/// - `chats`: newest first; `sessionId`, `characterId`, `characterName`,
///   `name` (the session's own, may be empty), `preview` (the last message,
///   at most 200 characters), `time` (ms), `messages`, `index`.
/// - `presets`: the prompt presets; `id`, `name`, `author`, `active` (the
///   one in use; none while a Studio preset runs).
/// - `personas`: `id`, `name`, `active` (the global persona).
final themeWidgetLibraryDataProvider = Provider<DynamicMap>((ref) {
  final characters = ref.watch(charactersProvider).value ?? const [];
  final chats = ref.watch(chatHistoryProvider).value ?? const [];
  final presets = ref.watch(presetListProvider).value ?? const [];
  final personas = ref.watch(personaListProvider).value ?? const [];
  final studio = ref.watch(studioFeatureEnabledProvider);
  final activePreset = ref.watch(activePresetIdProvider);
  final activePersona = ref.watch(activePersonaIdProvider);
  return <String, Object>{
    'presets': <Object>[
      for (final p in presets)
        <String, Object>{
          'id': p.id,
          'name': p.name,
          'author': p.author ?? '',
          'active': !studio && p.id == activePreset,
        },
    ],
    'personas': <Object>[
      for (final p in personas)
        <String, Object>{
          'id': p.id,
          'name': p.displayName?.trim().isNotEmpty == true
              ? p.displayName!.trim()
              : p.name,
          'active': p.id == activePersona,
        },
    ],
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

/// [library]'s lists that match [query], for `data.matches.<field id>`:
/// case-insensitive, on names (and tags and creator for characters, the
/// last message for chats). An empty query matches everything.
DynamicMap themeWidgetMatches(DynamicMap library, String query) {
  final q = query.trim().toLowerCase();
  List<Object> filter(String key, List<String> fields) {
    final all = (library[key] as List<Object>?) ?? const <Object>[];
    if (q.isEmpty) return all;
    return [
      for (final item in all)
        if (item is Map &&
            fields.any((f) {
              final v = item[f];
              if (v is String) return v.toLowerCase().contains(q);
              if (v is List) {
                return v.any((t) => '$t'.toLowerCase().contains(q));
              }
              return false;
            }))
          item,
    ];
  }

  return <String, Object>{
    'characters': filter('characters', const ['name', 'creator', 'tags']),
    'chats': filter('chats', const ['characterName', 'name', 'preview']),
    'presets': filter('presets', const ['name', 'author']),
    'personas': filter('personas', const ['name']),
  };
}
