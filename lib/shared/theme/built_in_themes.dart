import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_layout.dart';
import 'theme_preset.dart';

/// Catalog of ready-made themes curated by the authors, surfaced in the
/// "Built-In" tab of the theme presets screen.
///
/// These entries are *templates*, not live presets: tapping one in the
/// Built-In tab clones it into the user's own theme list (with a fresh `id`),
/// so the original stays pristine and can be re-installed at any time.
///
/// To add an author theme, append a [ThemePreset] here. The easiest path is to
/// design it in-app, export it (`action_export`), then paste the decoded JSON:
///
/// ```dart
/// ThemePreset.fromJson(<json map from the exported .json>),
/// ```
///
/// Give each one a stable, unique [ThemePreset.id] prefixed with `builtin_`
/// (e.g. `builtin_midnight`) so it can be recognised across app updates and
/// never collides with user-created (`custom_…`) or system (`default`) ids.
final List<ThemePreset> kBuiltInThemes = <ThemePreset>[kGlazeRTheme];

/// Glaze R — the look of RafiHDW's Glaze-R fork
/// (https://github.com/RafiHDW/Glaze-R): pure black with warm amber, solid
/// surfaces instead of glass, and the fork's app layout (a solid tab bar with
/// an accent capsule, sentence-case captions, accent-edged sheets, calm error
/// cards and fading page transitions — see app_layout.dart).
const kGlazeRTheme = ThemePreset(
  id: 'builtin_glaze_r',
  name: 'Glaze R',
  author: 'RafiHDW',
  themeMode: kThemeModeDark,
  accentColor: '#FFB347',
  bgColor: '#000000',
  uiColor: '#0D0C0A',
  uiTextColor: '#F2EDE8',
  uiTextGrayColor: '#BDB6AC',
  userBubbleColor: '#191612',
  charBubbleColor: '#0D0C0A',
  borderColor: '#262320',
  borderOpacity: 1,
  elementOpacity: 1,
  elementBlur: 0,
  bgBlur: 0,
  bgDim: 0,
  noiseOpacity: 0,
  bgNoiseOpacity: 0,
  uiFontWeight: 500,
  // Geist: the open (SIL OFL) stand-in for the fork's Neue Montreal, which is
  // not licensed for redistribution and has no Cyrillic.
  uiFontMode: 'geist',
  appLayout: <String, dynamic>{'base': kAppLayoutGlazeR},
);

/// Exposes the built-in theme catalog to the UI.
///
/// A provider (rather than the raw list) so the source can later be swapped for
/// an async one — a bundled asset bundle or a remote catalog — without touching
/// the theme presets screen.
final builtInThemesProvider = Provider<List<ThemePreset>>(
  (ref) => kBuiltInThemes,
);
