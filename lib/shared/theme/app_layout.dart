import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_skin.dart';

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
///   "app": {
///     "base": "glaze-r", "navBar": "bar", "transitions": "fade",
///     "screens": {
///       "/characters": { "preset": { "accentColor": "#7FB3FF" } },
///       "/chat/:charId": { "app": { "errors": "strip" } }
///     }
///   }
/// }
/// ```
///
/// `screens` restyles single screens, keyed by their route pattern: `preset`
/// overrides the theme's own look values there ([kScreenPresetKeys]), `app`
/// overrides the switches. See `screen_style.dart`.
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

/// Glaze's own layout. Every other one a theme can start from is an
/// [AppSkin] in the registry (app_skin.dart).
const String kAppLayoutGlaze = 'glaze';

/// The theme values a screen may override, with the JSON type each takes.
/// Values that live outside a screen — fonts, the background picture, chat
/// templates — are app-wide and stay out.
const kScreenPresetKeys = <String, Type>{
  'themeMode': String,
  'accentColor': String,
  'uiColor': String,
  'bgColor': String,
  'uiTextColor': String,
  'uiTextGrayColor': String,
  'borderColor': String,
  'bgBlur': num,
  'elementOpacity': num,
  'elementBlur': num,
  'uiFontWeight': num,
  'uiLetterSpacing': num,
  'borderWidth': num,
  'borderOpacity': num,
  'cornerScale': num,
  'noiseOpacity': num,
  'noiseIntensity': num,
  'bgNoiseOpacity': num,
  'bgNoiseIntensity': num,
  'bgDim': num,
};

/// One screen's overrides in a theme's `layout.app.screens`.
@immutable
class GlazeScreenStyle {
  /// Theme values to use on the screen, as in a theme file.
  final Map<String, dynamic> preset;

  /// Layout switches to use on the screen ([GlazeAppLayout.keys]).
  final Map<String, dynamic> app;

  const GlazeScreenStyle({this.preset = const {}, this.app = const {}});

  bool get isEmpty => preset.isEmpty && app.isEmpty;

  Map<String, dynamic> toJson() => {
    if (preset.isNotEmpty) 'preset': preset,
    if (app.isNotEmpty) 'app': app,
  };
}

@immutable
class GlazeAppLayout extends ThemeExtension<GlazeAppLayout> {
  /// The built-in layout the switches below started from.
  final String base;
  final AppNavBarStyle navBar;
  final AppHeaderCase headers;
  final AppSheetEdge sheetEdge;
  final AppErrorStyle errors;
  final AppTransitions transitions;

  /// Per-screen overrides by route pattern (`/characters`, `/chat/:charId`).
  final Map<String, GlazeScreenStyle> screens;

  const GlazeAppLayout({
    this.base = kAppLayoutGlaze,
    this.navBar = AppNavBarStyle.floating,
    this.headers = AppHeaderCase.upper,
    this.sheetEdge = AppSheetEdge.hairline,
    this.errors = AppErrorStyle.strip,
    this.transitions = AppTransitions.platform,
    this.screens = const {},
  });

  /// The classic Glaze look.
  static const glaze = GlazeAppLayout();

  /// The switches of the layout [name] names in the registry; Glaze's own
  /// for an unknown one.
  static GlazeAppLayout baseNamed(String? name) => AppSkins.named(name).layout;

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
      screens: _parseScreens(json['screens']),
    );
  }

  static Map<String, GlazeScreenStyle> _parseScreens(Object? raw) {
    final clean = _sanitizeScreens(raw);
    return {
      for (final e in clean.entries)
        e.key: GlazeScreenStyle(
          preset: (e.value['preset'] as Map<String, dynamic>?) ?? const {},
          app: (e.value['app'] as Map<String, dynamic>?) ?? const {},
        ),
    };
  }

  /// This layout with one screen's [GlazeScreenStyle.app] switches laid over
  /// it. The screen map itself is kept, so nested lookups still work.
  GlazeAppLayout forScreen(GlazeScreenStyle style) {
    if (style.app.isEmpty) return this;
    final over = GlazeAppLayout.fromJson({
      ..._switchesJson(),
      ...style.app,
      'base': base,
    });
    return over.copyWith(screens: screens);
  }

  Map<String, dynamic> _switchesJson() => {
    'base': base,
    'navBar': navBar.name,
    'headers': headers.name,
    'sheetEdge': sheetEdge.name,
    'errors': errors.name,
    'transitions': transitions.name,
  };

  /// The switches a theme file may set, with their allowed values. Used to
  /// clean an imported object and by the docs. `base` is apart: it names an
  /// app layout ([AppSkin]), registered in this build or not.
  static const keys = <String, List<String>>{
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
    final base = raw['base'];
    // Kept even when this build has no such layout: the theme then draws
    // with Glaze's own, and picks its layout up once one registers it.
    if (base is String && _layoutId.hasMatch(base.trim())) {
      out['base'] = base.trim();
    }
    out.addAll(_sanitizeSwitches(raw));
    final screens = _sanitizeScreens(raw['screens']);
    if (screens.isNotEmpty) out['screens'] = screens;
    return out;
  }

  /// What a layout id may look like: `glaze`, `glaze-r`, `my_layout2`.
  static final _layoutId = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');

  static Map<String, dynamic> _sanitizeSwitches(Map<dynamic, dynamic> raw) {
    final out = <String, dynamic>{};
    for (final entry in keys.entries) {
      final value = raw[entry.key];
      if (value is String && entry.value.contains(value.trim())) {
        out[entry.key] = value.trim();
      }
    }
    return out;
  }

  /// Most screens a theme may style; a route pattern is at most 200 chars.
  static const _maxScreens = 64;

  static Map<String, dynamic> _sanitizeScreens(Object? raw) {
    if (raw is! Map) return const <String, dynamic>{};
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (out.length >= _maxScreens) break;
      final route = entry.key;
      final value = entry.value;
      if (route is! String || value is! Map) continue;
      final key = route.trim();
      if (!key.startsWith('/') || key.length > 200) continue;
      final preset = <String, dynamic>{};
      final rawPreset = value['preset'];
      if (rawPreset is Map) {
        for (final p in kScreenPresetKeys.entries) {
          final v = rawPreset[p.key];
          if (p.value == String && v is String && v.trim().length <= 64) {
            preset[p.key] = v.trim();
          } else if (p.value == num && v is num && v.isFinite) {
            preset[p.key] = v;
          }
        }
      }
      final rawApp = value['app'];
      final app = rawApp is Map
          ? _sanitizeSwitches(rawApp)
          : const <String, dynamic>{};
      if (preset.isEmpty && app.isEmpty) continue;
      out[key] = {
        if (preset.isNotEmpty) 'preset': preset,
        if (app.isNotEmpty) 'app': app,
      };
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
    Map<String, GlazeScreenStyle>? screens,
  }) => GlazeAppLayout(
    base: base ?? this.base,
    navBar: navBar ?? this.navBar,
    headers: headers ?? this.headers,
    sheetEdge: sheetEdge ?? this.sheetEdge,
    errors: errors ?? this.errors,
    transitions: transitions ?? this.transitions,
    screens: screens ?? this.screens,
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
      other.transitions == transitions &&
      _screensJson(other.screens) == _screensJson(screens);

  @override
  int get hashCode => Object.hash(
    base,
    navBar,
    headers,
    sheetEdge,
    errors,
    transitions,
    _screensJson(screens),
  );

  static String _screensJson(Map<String, GlazeScreenStyle> screens) =>
      screens.isEmpty
      ? ''
      : jsonEncode({for (final e in screens.entries) e.key: e.value.toJson()});
}
