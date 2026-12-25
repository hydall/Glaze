import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'theme_widgets/theme_element.dart';
import 'theme_widgets/theme_widgets_spec.dart';

/// The app's own layout — how the Flutter screens around the chat are drawn —
/// as a theme preset chooses it (`ThemePreset.appLayout`).
///
/// Three levels. The light one is a set of named switches Glaze's own widgets
/// read (tab bar, app bar, settings groups, captions, sheet edge, errors, transitions); a theme sets
/// any of them, the rest keep the classic look. The middle one is parts of the
/// UI kit the theme draws itself wherever they appear ([elements]). The heavy
/// one is screens of the theme's own ([widgets]): a theme cannot ship Dart code, so it ships
/// Remote Flutter Widgets source that Glaze draws in place of a screen, on a
/// page of its own or in a slot of the chrome. Glaze names no theme and no
/// layout: whatever a theme looks like comes from its file. Unknown names
/// and values are ignored, so a theme written for a newer build still loads.
///
/// Theme file shape (docs/THEME_LAYOUTS.md § App layout):
///
/// ```json
/// "layout": {
///   "app": {
///     "navBar": "bar", "transitions": "fade",
///     "screens": {
///       "/characters": { "preset": { "accentColor": "#7FB3FF" } },
///       "/chat/:charId": { "app": { "errors": "strip" } },
///       "/": { "widget": "Home" }
///     },
///     "elements": { "row": "MyRow", "group": "MyGroup" },
///     "widgets": "import core.widgets; import glaze; widget Home = ...;"
///   }
/// }
/// ```
///
/// `screens` restyles single screens, keyed by their route pattern: `preset`
/// overrides the theme's own look values there ([kScreenPresetKeys]), `app`
/// overrides the switches, `elements` the kit elements, `widget` draws one of the theme's widgets in its
/// place. See `screen_style.dart` and `theme_widgets/`.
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

enum AppBarStyle {
  /// The floating glass bar with rounded corners and the Glaze logo.
  glass,

  /// A plain bar on the background: back arrow, a large title, actions.
  flat,
}

enum AppGroupStyle {
  /// Each settings group is a card.
  cards,

  /// Groups drop their cards: rows on the background with a faint hairline
  /// between them, labels in the text colour and icons in the accent.
  quiet,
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

  /// The theme's widget ([GlazeAppLayout.widgets]) drawn in place of the
  /// screen, or null to keep Glaze's.
  final String? widget;

  /// Kit elements drawn differently here ([GlazeAppLayout.elements]);
  /// [kGlazeElement] puts Glaze's own back.
  final Map<String, String> elements;

  const GlazeScreenStyle({
    this.preset = const {},
    this.app = const {},
    this.elements = const {},
    this.widget,
  });

  bool get isEmpty =>
      preset.isEmpty && app.isEmpty && elements.isEmpty && widget == null;

  Map<String, dynamic> toJson() => {
    if (preset.isNotEmpty) 'preset': preset,
    if (app.isNotEmpty) 'app': app,
    if (elements.isNotEmpty) 'elements': elements,
    if (widget != null) 'widget': widget,
  };
}

@immutable
class GlazeAppLayout extends ThemeExtension<GlazeAppLayout> {
  final AppNavBarStyle navBar;
  final AppBarStyle appBar;
  final AppGroupStyle groups;
  final AppHeaderCase headers;
  final AppSheetEdge sheetEdge;
  final AppErrorStyle errors;
  final AppTransitions transitions;

  /// Per-screen overrides by route pattern (`/characters`, `/chat/:charId`).
  final Map<String, GlazeScreenStyle> screens;

  /// UI-kit elements ([kThemeElements]) the theme draws with its [widgets]
  /// wherever they appear: element name to widget name.
  final Map<String, String> elements;

  /// The theme's own widgets, pages and chrome slots.
  final ThemeWidgetsSpec widgets;

  const GlazeAppLayout({
    this.navBar = AppNavBarStyle.floating,
    this.appBar = AppBarStyle.glass,
    this.groups = AppGroupStyle.cards,
    this.headers = AppHeaderCase.upper,
    this.sheetEdge = AppSheetEdge.hairline,
    this.errors = AppErrorStyle.strip,
    this.transitions = AppTransitions.platform,
    this.screens = const {},
    this.elements = const {},
    this.widgets = ThemeWidgetsSpec.empty,
  });

  /// The classic Glaze look.
  static const glaze = GlazeAppLayout();

  /// Reads a theme's `appLayout` object. Anything missing, unknown or of the
  /// wrong type keeps the classic value.
  factory GlazeAppLayout.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return glaze;
    const base = glaze;
    T pick<T extends Enum>(List<T> values, String key, T fallback) {
      final raw = json[key];
      if (raw is! String) return fallback;
      for (final v in values) {
        if (v.name == raw.trim()) return v;
      }
      return fallback;
    }

    return GlazeAppLayout(
      navBar: pick(AppNavBarStyle.values, 'navBar', base.navBar),
      appBar: pick(AppBarStyle.values, 'appBar', base.appBar),
      groups: pick(AppGroupStyle.values, 'groups', base.groups),
      headers: pick(AppHeaderCase.values, 'headers', base.headers),
      sheetEdge: pick(AppSheetEdge.values, 'sheetEdge', base.sheetEdge),
      errors: pick(AppErrorStyle.values, 'errors', base.errors),
      transitions: pick(AppTransitions.values, 'transitions', base.transitions),
      screens: _parseScreens(json['screens']),
      elements: _sanitizeElements(json['elements']),
      widgets: ThemeWidgetsSpec.fromJson(json),
    );
  }

  static Map<String, GlazeScreenStyle> _parseScreens(Object? raw) {
    final clean = _sanitizeScreens(raw);
    return {
      for (final e in clean.entries)
        e.key: GlazeScreenStyle(
          preset: (e.value['preset'] as Map<String, dynamic>?) ?? const {},
          app: (e.value['app'] as Map<String, dynamic>?) ?? const {},
          elements: _sanitizeElements(e.value['elements']),
          widget: e.value['widget'] as String?,
        ),
    };
  }

  /// This layout with one screen's switches and elements laid over it. The screen map itself is kept, so nested lookups still work.
  GlazeAppLayout forScreen(GlazeScreenStyle style) {
    if (style.app.isEmpty && style.elements.isEmpty) return this;
    final over = GlazeAppLayout.fromJson({..._switchesJson(), ...style.app});
    return over.copyWith(
      screens: screens,
      elements: {...elements, ...style.elements},
      widgets: widgets,
    );
  }

  Map<String, dynamic> _switchesJson() => {
    'navBar': navBar.name,
    'appBar': appBar.name,
    'groups': groups.name,
    'headers': headers.name,
    'sheetEdge': sheetEdge.name,
    'errors': errors.name,
    'transitions': transitions.name,
  };

  /// The switches a theme file may set, with their allowed values. Used to
  /// clean an imported object and by the docs.
  static const keys = <String, List<String>>{
    'navBar': ['floating', 'bar'],
    'appBar': ['glass', 'flat'],
    'groups': ['cards', 'quiet'],
    'headers': ['upper', 'sentence'],
    'sheetEdge': ['hairline', 'accent'],
    'errors': ['strip', 'calm'],
    'transitions': ['platform', 'fade'],
  };

  /// Keeps only known keys with allowed values, so an imported theme cannot
  /// smuggle anything else into the preset.
  static Map<String, dynamic> sanitize(Object? raw) {
    if (raw is! Map) return const <String, dynamic>{};
    final out = <String, dynamic>{..._sanitizeSwitches(raw)};
    final screens = _sanitizeScreens(raw['screens']);
    if (screens.isNotEmpty) out['screens'] = screens;
    final elements = _sanitizeElements(raw['elements']);
    if (elements.isNotEmpty) out['elements'] = elements;
    out.addAll(ThemeWidgetsSpec.sanitize(raw));
    return out;
  }

  /// A widget name in `screens[route].widget`.
  static final _widgetName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,63}$');

  static Map<String, String> _sanitizeElements(Object? raw) => {
    if (raw is Map)
      for (final name in kThemeElements)
        if (raw[name] case final String widget
            when _widgetName.hasMatch(widget))
          name: widget,
  };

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
      final rawWidget = value['widget'];
      final widget = rawWidget is String && _widgetName.hasMatch(rawWidget)
          ? rawWidget
          : null;
      final elements = _sanitizeElements(value['elements']);
      if (preset.isEmpty &&
          app.isEmpty &&
          elements.isEmpty &&
          widget == null) {
        continue;
      }
      out[key] = {
        if (preset.isNotEmpty) 'preset': preset,
        if (app.isNotEmpty) 'app': app,
        if (elements.isNotEmpty) 'elements': elements,
        'widget': ?widget,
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
    AppNavBarStyle? navBar,
    AppBarStyle? appBar,
    AppGroupStyle? groups,
    AppHeaderCase? headers,
    AppSheetEdge? sheetEdge,
    AppErrorStyle? errors,
    AppTransitions? transitions,
    Map<String, GlazeScreenStyle>? screens,
    Map<String, String>? elements,
    ThemeWidgetsSpec? widgets,
  }) => GlazeAppLayout(
    navBar: navBar ?? this.navBar,
    appBar: appBar ?? this.appBar,
    groups: groups ?? this.groups,
    headers: headers ?? this.headers,
    sheetEdge: sheetEdge ?? this.sheetEdge,
    errors: errors ?? this.errors,
    transitions: transitions ?? this.transitions,
    screens: screens ?? this.screens,
    elements: elements ?? this.elements,
    widgets: widgets ?? this.widgets,
  );

  /// Switches are discrete: a theme change swaps them at the midpoint.
  @override
  GlazeAppLayout lerp(covariant GlazeAppLayout? other, double t) =>
      (other == null || t < 0.5) ? this : other;

  @override
  bool operator ==(Object other) =>
      other is GlazeAppLayout &&
      other.navBar == navBar &&
      other.appBar == appBar &&
      other.groups == groups &&
      other.headers == headers &&
      other.sheetEdge == sheetEdge &&
      other.errors == errors &&
      other.transitions == transitions &&
      mapEquals(other.elements, elements) &&
      other.widgets == widgets &&
      _screensJson(other.screens) == _screensJson(screens);

  @override
  int get hashCode => Object.hash(
    navBar,
    appBar,
    groups,
    headers,
    sheetEdge,
    errors,
    transitions,
    _screensJson(screens),
    jsonEncode(elements),
    widgets,
  );

  static String _screensJson(Map<String, GlazeScreenStyle> screens) =>
      screens.isEmpty
      ? ''
      : jsonEncode({for (final e in screens.entries) e.key: e.value.toJson()});
}
