import 'package:flutter/material.dart';

/// The app's own layout — how the Flutter screens around the chat are drawn —
/// as a theme preset chooses it (`ThemePreset.appLayout`).
///
/// A theme cannot ship Dart code, so this is a set of named switches the app
/// knows how to draw, not templates. A theme picks a [base] (a complete,
/// built-in layout) and may then override single switches. Unknown names and
/// values are ignored, so a theme written for a newer build still loads.
///
/// Theme file shape (docs/THEME_LAYOUTS.md § App layout):
///
/// ```json
/// "layout": {
///   "app": { "base": "glaze-r", "navBar": "bar", "transitions": "fade" }
/// }
/// ```
///
/// Read it in a widget with [GlazeAppLayout.of]; it rides on the [ThemeData]
/// as a [ThemeExtension], so a widget that already reads the theme needs no
/// provider for it.
enum AppNavBarStyle {
  /// The floating glass pill with icons over labels.
  floating,

  /// A solid bar along the bottom edge; the active tab sits in an accent
  /// capsule and taps draw no ripple.
  bar,
}

enum AppHeaderCase {
  /// Section captions in capitals.
  upper,

  /// Section captions as written, in the accent colour.
  sentence,
}

enum AppSheetEdge {
  /// A hairline along the sheet's top edge.
  hairline,

  /// The theme's accent along the sheet's top edge.
  accent,
}

enum AppErrorStyle {
  /// Red frame with an `ERROR` strip, as the chat draws a failed reply.
  strip,

  /// The theme's error colour, an icon and a sentence-case title.
  calm,
}

enum AppTransitions {
  /// The platform's own page transition.
  platform,

  /// Pages fade through each other.
  fade,
}

/// The built-in layouts a theme can start from.
const String kAppLayoutGlaze = 'glaze';
const String kAppLayoutGlazeR = 'glaze-r';

const kAppLayoutBases = <String>[kAppLayoutGlaze, kAppLayoutGlazeR];

@immutable
class GlazeAppLayout extends ThemeExtension<GlazeAppLayout> {
  /// The built-in layout the switches below started from.
  final String base;
  final AppNavBarStyle navBar;
  final AppHeaderCase headers;
  final AppSheetEdge sheetEdge;
  final AppErrorStyle errors;
  final AppTransitions transitions;

  const GlazeAppLayout({
    this.base = kAppLayoutGlaze,
    this.navBar = AppNavBarStyle.floating,
    this.headers = AppHeaderCase.upper,
    this.sheetEdge = AppSheetEdge.hairline,
    this.errors = AppErrorStyle.strip,
    this.transitions = AppTransitions.platform,
  });

  /// The classic Glaze look.
  static const glaze = GlazeAppLayout();

  /// The look of RafiHDW's Glaze-R fork.
  static const glazeR = GlazeAppLayout(
    base: kAppLayoutGlazeR,
    navBar: AppNavBarStyle.bar,
    headers: AppHeaderCase.sentence,
    sheetEdge: AppSheetEdge.accent,
    errors: AppErrorStyle.calm,
    transitions: AppTransitions.fade,
  );

  static GlazeAppLayout baseNamed(String? name) => switch (name) {
    kAppLayoutGlazeR => glazeR,
    _ => glaze,
  };

  /// Reads a theme's `appLayout` object. Anything missing, unknown or of the
  /// wrong type falls back to the base's value.
  factory GlazeAppLayout.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return glaze;
    final rawBase = json['base'];
    final base = baseNamed(rawBase is String ? rawBase.trim() : null);
    T pick<T extends Enum>(List<T> values, String key, T fallback) {
      final raw = json[key];
      if (raw is! String) return fallback;
      for (final v in values) {
        if (v.name == raw.trim()) return v;
      }
      return fallback;
    }

    return GlazeAppLayout(
      base: base.base,
      navBar: pick(AppNavBarStyle.values, 'navBar', base.navBar),
      headers: pick(AppHeaderCase.values, 'headers', base.headers),
      sheetEdge: pick(AppSheetEdge.values, 'sheetEdge', base.sheetEdge),
      errors: pick(AppErrorStyle.values, 'errors', base.errors),
      transitions: pick(AppTransitions.values, 'transitions', base.transitions),
    );
  }

  /// The keys a theme file may set, with their allowed values. Used to clean
  /// an imported object and by the docs.
  static const keys = <String, List<String>>{
    'base': kAppLayoutBases,
    'navBar': ['floating', 'bar'],
    'headers': ['upper', 'sentence'],
    'sheetEdge': ['hairline', 'accent'],
    'errors': ['strip', 'calm'],
    'transitions': ['platform', 'fade'],
  };

  /// Keeps only known keys with allowed values, so an imported theme cannot
  /// smuggle anything else into the preset.
  static Map<String, dynamic> sanitize(Object? raw) {
    if (raw is! Map) return const <String, dynamic>{};
    final out = <String, dynamic>{};
    for (final entry in keys.entries) {
      final value = raw[entry.key];
      if (value is String && entry.value.contains(value.trim())) {
        out[entry.key] = value.trim();
      }
    }
    return out;
  }

  /// The layout of [context]'s theme, or the classic one when the theme
  /// carries none (tests, bare `MaterialApp`s).
  static GlazeAppLayout of(BuildContext context) =>
      Theme.of(context).extension<GlazeAppLayout>() ?? glaze;

  /// Page transitions for [ThemeData.pageTransitionsTheme], or null to keep
  /// the platform's.
  PageTransitionsTheme? get pageTransitionsTheme => switch (transitions) {
    AppTransitions.platform => null,
    AppTransitions.fade => const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  };

  @override
  GlazeAppLayout copyWith({
    String? base,
    AppNavBarStyle? navBar,
    AppHeaderCase? headers,
    AppSheetEdge? sheetEdge,
    AppErrorStyle? errors,
    AppTransitions? transitions,
  }) => GlazeAppLayout(
    base: base ?? this.base,
    navBar: navBar ?? this.navBar,
    headers: headers ?? this.headers,
    sheetEdge: sheetEdge ?? this.sheetEdge,
    errors: errors ?? this.errors,
    transitions: transitions ?? this.transitions,
  );

  /// Switches are discrete: a theme change swaps them at the midpoint.
  @override
  GlazeAppLayout lerp(covariant GlazeAppLayout? other, double t) =>
      (other == null || t < 0.5) ? this : other;

  @override
  bool operator ==(Object other) =>
      other is GlazeAppLayout &&
      other.base == base &&
      other.navBar == navBar &&
      other.headers == headers &&
      other.sheetEdge == sheetEdge &&
      other.errors == errors &&
      other.transitions == transitions;

  @override
  int get hashCode =>
      Object.hash(base, navBar, headers, sheetEdge, errors, transitions);
}
