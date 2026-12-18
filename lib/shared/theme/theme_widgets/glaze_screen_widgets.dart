import 'package:flutter/material.dart';
import 'package:rfw/rfw.dart';

import '../../../features/embeddings/embeddings_screen.dart';
import '../../../features/lorebooks/lorebook_list_screen.dart';
import '../../../features/personas/persona_list_screen.dart';
import '../../../features/presets/preset_list_screen.dart';
import '../../../features/regex/regex_sheet.dart';
import '../../../features/settings/api_settings_screen.dart';
import '../../widgets/sheet_view.dart';

/// Glaze's own screens a theme can draw inside one of its screens, by the
/// name `AppScreen` takes.
final Map<String, Widget Function()> _screens = {
  'api': () => const ApiSettingsScreen(startExpanded: true),
  'presets': () => const PresetListScreen(startExpanded: true),
  'personas': () => const PersonaListScreen(startExpanded: true),
  'lorebooks': () => const LorebookListScreen(startExpanded: true),
  'regex': () => const RegexSheet(startExpanded: true),
  'embeddings': () => const EmbeddingsScreen(startExpanded: true),
};

/// Names `AppScreen` accepts.
Iterable<String> get kThemeAppScreens => _screens.keys;

/// The `glaze` widgets that draw Glaze's own screens (glaze_widget_catalog.dart
/// lists them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `AppScreen` | `name` (`api`, `presets`, `personas`, `lorebooks`, `regex`, `embeddings`), `title`, `below` : the screen, as part of this one; until the user steps into it (a folder, an editor) it shows `title` and no back button, and `below` goes under its header |
final Map<String, LocalWidgetBuilder> glazeScreenWidgets = {
  'AppScreen': (context, source) {
    final screen = _screens[source.v<String>(['name'])];
    if (screen == null) return const SizedBox.shrink();
    final below = source.optionalChild(['below']);
    return SheetViewEmbed(
      title: source.v<String>(['title']),
      below: below,
      child: screen(),
    );
  },
};
