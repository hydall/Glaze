import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rfw/rfw.dart';

import '../../../core/db/repositories/character_repo.dart';
import '../../../core/models/character.dart';
import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/character_folder_provider.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/state/studio_feature_provider.dart';
import '../../../features/character_list/character_selection_provider.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../../features/chat_history/chat_history_selection_provider.dart';
import '../../../features/personas/persona_list_provider.dart';
import '../../../features/presets/preset_list_provider.dart';

/// The user's library as a theme's widgets see it (`data.characters`,
/// `data.chats`). Read-only, ids and plain values only: a widget acts on an
/// item by firing an event with its id (theme_widget_view.dart).
///
/// - `characters`: every character as [themeCharacterItem] gives it.
///   Hidden characters are left out.
/// - `chats`: newest first; `sessionId`, `characterId`, `characterName`,
///   `name` (the session's own, may be empty), `preview` (the last message,
///   at most 200 characters), `time` (ms), `messages`, `index`.
/// - `presets`: the prompt presets; `id`, `name`, `author`, `active` (the
///   one in use; none while a Studio preset runs).
/// - `personas`: `id`, `name`, `active` (the global persona).
/// - `folders`: the user's character folders in their order; `id`, `name`,
///   `count` (characters in it).
/// - `selection`: the library's multi-select; `active`, `ids` (list),
///   `count`.
/// - `chatSelection`: the chat list's multi-select; `active`, `ids`,
///   `count`.
final themeWidgetLibraryDataProvider = Provider<DynamicMap>((ref) {
  final characters = ref.watch(charactersProvider).value ?? const [];
  final chats = ref.watch(chatHistoryProvider).value ?? const [];
  final presets = ref.watch(presetListProvider).value ?? const [];
  final personas = ref.watch(personaListProvider).value ?? const [];
  final studio = ref.watch(studioFeatureEnabledProvider);
  final activePreset = ref.watch(activePresetIdProvider);
  final activePersona = ref.watch(activePersonaIdProvider);
  final stats = ref.watch(variantGroupStatsProvider).value ?? const {};
  final folders = ref.watch(characterFoldersProvider).value ?? const [];
  final members =
      ref.watch(folderMembershipsProvider).value ?? FolderMemberships.empty;
  final selection = ref.watch(characterSelectionProvider);
  final chatSelection = ref.watch(chatHistorySelectionProvider);
  return <String, Object>{
    'chatSelection': <String, Object>{
      'active': chatSelection.active,
      'ids': <Object>[...chatSelection.sessionIds],
      'count': chatSelection.count,
    },
    'folders': <Object>[
      for (final f in folders)
        <String, Object>{
          'id': f.id,
          'name': f.name,
          'count': members.charsIn(f.id).length,
        },
    ],
    'selection': <String, Object>{
      'active': selection.active,
      'ids': <Object>[...selection.ids],
      'count': selection.count,
    },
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
        if (!c.hidden) themeCharacterItem(c, stats),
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

/// [c] as a theme's widgets see it: `id`, `name` (the display name when it
/// has one), `creator`, `tags` (list), `fav` (this character), `groupFav`
/// (any of its variations), `variations` (how many the group has, 1 for a
/// lone character), `variant` (this variation's name, may be empty),
/// `hasArt`, `color` (the card colour, ARGB; absent when unset), `createdAt`
/// and `updatedAt` (ms).
DynamicMap themeCharacterItem(
  Character c,
  Map<String, VariantGroupStats> stats,
) {
  final group = stats[c.variantGroupId.isEmpty ? c.id : c.variantGroupId];
  final color = _hexColor(c.color);
  final display = c.displayName?.trim();
  return <String, Object>{
    'id': c.id,
    'name': display != null && display.isNotEmpty ? display : c.name,
    'creator': c.creator ?? '',
    'tags': <Object>[...c.tags],
    'fav': c.fav,
    'groupFav': group?.anyFav ?? c.fav,
    'variations': group?.count ?? 1,
    'variant': c.variantName?.trim() ?? '',
    'hasArt': c.avatarPath?.isNotEmpty ?? false,
    'color': ?color,
    'createdAt': c.createdAt,
    'updatedAt': c.updatedAt,
  };
}

int? _hexColor(String? raw) {
  final hex = raw?.trim().replaceFirst('#', '');
  if (hex == null || hex.length != 6) return null;
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : 0xFF000000 | value;
}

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
    'surfaceContainer': c(cs.surfaceContainer),
    'surfaceHighest': c(cs.surfaceContainerHighest),
    // The accent a quarter of the way to black: the far end of an accent
    // gradient.
    'accentDeep': c(Color.lerp(cs.primary, Colors.black, 0.25)!),
    // The accent at 16%: a highlighted row's fill.
    'accentSoft': c(cs.primary.withValues(alpha: .16)),
    'outline': c(cs.outline),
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
/// desktop width), `size` (`compact` under 600, `medium` under 840,
/// `expanded`), `top` and `bottom` (the system bars, or a sheet's handle,
/// to keep clear of).
DynamicMap themeWidgetScreen(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final padding = MediaQuery.paddingOf(context);
  return <String, Object>{
    'width': size.width,
    'height': size.height,
    'wide': size.width >= 840,
    // Material's window size classes.
    'size': size.width < 600
        ? 'compact'
        : size.width < 840
        ? 'medium'
        : 'expanded',
    'top': padding.top,
    'bottom': padding.bottom,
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
