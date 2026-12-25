import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The screens a theme brings with it: Remote Flutter Widgets (`package:rfw`)
/// source and where Glaze draws each widget.
///
/// A theme cannot ship Dart code, so it ships a description of its widgets
/// instead, in rfw's text format. Glaze parses it, offers it a catalog of
/// building blocks and the user's data, and draws the result natively (see
/// `theme_widget_view.dart`). Glaze itself names no theme and no screen set:
/// everything here comes from the theme file.
///
/// Theme file shape, inside `layout.app` (docs/THEME_LAYOUTS.md § Theme
/// screens):
///
/// ```json
/// "widgets": "import core.widgets; import glaze; widget Home = ...;",
/// "screens": { "/characters": { "widget": "Home" } },
/// "pages": { "setup": "SetupPage" },
/// "slots": { "navBar": "TabBar" },
/// "tabs": [ { "glaze": "chats" }, { "page": "setup", "label": "setup",
///            "icon": "tools" }, { "glaze": "menu" } ],
/// "strings": { "en": { "hello": "Hello" }, "ru": { "hello": "Привет" } }
/// ```
///
/// `screens[route].widget` is read by `GlazeScreenStyle`; the rest lives here.
@immutable
class ThemeWidgetsSpec {
  /// The rfw library: `widget Name = ...;` declarations, importing the
  /// libraries Glaze offers (`core.widgets`, `core.material`, `glaze`). A
  /// theme file may give it as one string or as a list of lines.
  final String source;

  /// Pages of the theme's own, opened at `/t/<name>`: page name to widget.
  final Map<String, String> pages;

  /// Parts of Glaze's own chrome the theme draws instead ([kThemeSlots]):
  /// slot name to widget.
  final Map<String, String> slots;

  /// The theme's own strings by language code, handed to its widgets as
  /// `data.strings` in the user's language (English when it has none).
  final Map<String, Map<String, String>> strings;

  /// The tab bar's tabs in order, or empty for Glaze's four. A tab is one of
  /// Glaze's ([kGlazeTabs]) or one of the theme's [pages].
  final List<ThemeTab> tabs;

  /// The starting values of the theme's own state (`data.vars`), by name:
  /// strings, numbers and booleans.
  final Map<String, Object> state;

  const ThemeWidgetsSpec({
    this.source = '',
    this.pages = const {},
    this.slots = const {},
    this.strings = const {},
    this.tabs = const [],
    this.state = const {},
  });

  static const empty = ThemeWidgetsSpec();

  /// No widget source: the theme draws nothing of its own (its [tabs] may
  /// still rearrange Glaze's).
  bool get isEmpty => source.trim().isEmpty;

  /// Reads the theme-widget keys of a sanitized `layout.app` object.
  factory ThemeWidgetsSpec.fromJson(Map<String, dynamic> json) {
    final clean = sanitize(json);
    if (clean.isEmpty) return empty;
    return ThemeWidgetsSpec(
      tabs: [
        for (final t in (clean['tabs'] as List?) ?? const [])
          ThemeTab._fromClean(t as Map<String, dynamic>),
      ],
      source: clean['widgets'] as String? ?? '',
      state: {...?(clean['state'] as Map<String, Object>?)},
      pages: _stringMap(clean['pages']),
      slots: _stringMap(clean['slots']),
      strings: {
        for (final e in ((clean['strings'] as Map?) ?? const {}).entries)
          e.key as String: _stringMap(e.value),
      },
    );
  }

  Map<String, dynamic> toJson() => {
    if (source.isNotEmpty) 'widgets': source,
    if (pages.isNotEmpty) 'pages': pages,
    if (slots.isNotEmpty) 'slots': slots,
    if (strings.isNotEmpty) 'strings': strings,
    if (tabs.isNotEmpty) 'tabs': [for (final t in tabs) t.toJson()],
    if (state.isNotEmpty) 'state': state,
  };

  /// The strings for [languageCode], English, or none.
  Map<String, String> stringsFor(String languageCode) =>
      strings[languageCode] ?? strings['en'] ?? const {};

  // ── Import ────────────────────────────────────────────────────────────────

  /// Largest widget source a theme may carry.
  static const maxSourceLength = 512 * 1024;

  /// Most pages, slots and strings per language a theme may declare.
  static const maxEntries = 64;
  static const maxStrings = 2000;

  /// A widget, page or string name: `Home`, `setup_page`, `tab.title`.
  static final _name = RegExp(r'^[A-Za-z_][A-Za-z0-9_.\-]{0,63}$');
  static final _lang = RegExp(r'^[a-z]{2,3}([_-][A-Za-z]{2,4})?$');

  /// Keeps only the theme-widget keys of [raw] with well-formed values.
  ///
  /// Widget source that names a URL scheme (`https:`, `file:`…) is dropped
  /// whole: a theme's widgets draw what the theme bundles and what Glaze
  /// hands them, and never reach out to the network or the disk.
  static Map<String, dynamic> sanitize(Map<dynamic, dynamic> raw) {
    final out = <String, dynamic>{};
    // One string, or a list of lines: JSON has no multi-line strings.
    final rawSource = raw['widgets'];
    final source = rawSource is List && rawSource.every((l) => l is String)
        ? rawSource.join('\n')
        : rawSource;
    if (source is String &&
        source.trim().isNotEmpty &&
        source.length <= maxSourceLength &&
        !_urlScheme.hasMatch(source)) {
      out['widgets'] = source;
    }
    final pages = _cleanNames(raw['pages']);
    if (pages.isNotEmpty) out['pages'] = pages;
    final slots = _cleanNames(raw['slots'], allowed: kThemeSlots);
    if (slots.isNotEmpty) out['slots'] = slots;
    final strings = _cleanStrings(raw['strings']);
    if (strings.isNotEmpty) out['strings'] = strings;
    final tabs = _cleanTabs(raw['tabs']);
    if (tabs.isNotEmpty) out['tabs'] = tabs;
    final state = _cleanState(raw['state']);
    if (state.isNotEmpty) out['state'] = state;
    return out;
  }

  /// Tabs: each Glaze tab at most once, at most [kMaxThemePageTabs] page
  /// tabs, [kMaxThemeTabs] in all. Fewer than two leaves Glaze's own.
  /// Scalar starting values under valid names; strings at most 200 long.
  static Map<String, Object> _cleanState(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, Object>{};
    for (final e in raw.entries) {
      if (out.length >= maxEntries) break;
      final key = e.key;
      final value = e.value;
      if (key is! String || !_name.hasMatch(key)) continue;
      if (value is bool || (value is num && value.isFinite)) {
        out[key] = value as Object;
      } else if (value is String && value.length <= 200) {
        out[key] = value;
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _cleanTabs(Object? raw) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    var pageTabs = 0;
    for (final entry in raw) {
      if (out.length >= kMaxThemeTabs) break;
      if (entry is! Map) continue;
      final glaze = entry['glaze'];
      final page = entry['page'];
      final tab = <String, dynamic>{};
      if (glaze is String && kGlazeTabs.containsKey(glaze)) {
        if (!seen.add(glaze)) continue;
        tab['glaze'] = glaze;
      } else if (page is String && _name.hasMatch(page)) {
        if (pageTabs >= kMaxThemePageTabs) continue;
        pageTabs++;
        tab['page'] = page;
      } else {
        continue;
      }
      for (final key in const ['label', 'icon']) {
        final v = entry[key];
        if (v is String && v.trim().isNotEmpty && v.length <= 40) {
          tab[key] = v.trim();
        }
      }
      out.add(tab);
    }
    return out.length >= 2 ? out : const [];
  }

  static final _urlScheme = RegExp(
    r'\b(https?|file|ftp|wss?|content|ms-appx|blob):',
    caseSensitive: false,
  );

  static Map<String, String> _cleanNames(Object? raw, {Set<String>? allowed}) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final e in raw.entries) {
      if (out.length >= maxEntries) break;
      final key = e.key;
      final value = e.value;
      if (key is! String || value is! String) continue;
      if (!_name.hasMatch(key) || !_name.hasMatch(value)) continue;
      if (allowed != null && !allowed.contains(key)) continue;
      out[key] = value;
    }
    return out;
  }

  static Map<String, Map<String, String>> _cleanStrings(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, Map<String, String>>{};
    for (final lang in raw.entries) {
      if (out.length >= maxEntries) break;
      final code = lang.key;
      final table = lang.value;
      if (code is! String || !_lang.hasMatch(code) || table is! Map) continue;
      final clean = <String, String>{};
      for (final e in table.entries) {
        if (clean.length >= maxStrings) break;
        final key = e.key;
        final value = e.value;
        if (key is String &&
            _name.hasMatch(key) &&
            value is String &&
            value.length <= 4000) {
          clean[key] = value;
        }
      }
      if (clean.isNotEmpty) out[code] = clean;
    }
    return out;
  }

  static Map<String, String> _stringMap(Object? raw) => raw is Map
      ? {for (final e in raw.entries) e.key as String: e.value as String}
      : const {};

  // ── Equality ──────────────────────────────────────────────────────────────

  @override
  bool operator ==(Object other) =>
      other is ThemeWidgetsSpec &&
      other.source == source &&
      mapEquals(other.pages, pages) &&
      mapEquals(other.slots, slots) &&
      listEquals(other.tabs, tabs) &&
      mapEquals(other.state, state) &&
      other.strings.length == strings.length &&
      strings.entries.every((e) => mapEquals(other.strings[e.key], e.value));

  @override
  int get hashCode => Object.hash(
    source,
    jsonEncode(pages),
    jsonEncode(slots),
    strings.length,
    Object.hashAll(tabs),
    jsonEncode(state),
  );
}

/// Parts of Glaze's own chrome a theme may draw itself.
///
/// - `navBar`: the tab bar along the bottom of a phone held upright. Its
///   widget gets `data.tabs` (`index`, `label`, `active`) and fires
///   `selectTab` with `{index}`.
/// - `characterPage`: a character's page, the sheet the library opens. Its
///   widget gets `data.character` (theme_character_page.dart) and fires the
///   page's events: `resumeChat`, `newChat`, `openSession {index}`,
///   `allChats`, `importChat`, `characterMenu`, `editCharacter`.
const kThemeSlots = {'navBar', 'characterPage'};

/// Glaze's own tabs a theme may list, by the name it lists them with, with
/// their shell branch.
const kGlazeTabs = {'chats': 0, 'characters': 1, 'tools': 2, 'menu': 3};

/// Most tabs a theme's tab bar may have, and most of them its own pages.
const kMaxThemeTabs = 6;
const kMaxThemePageTabs = 4;

/// One tab of a theme's tab bar.
@immutable
class ThemeTab {
  /// One of [kGlazeTabs], or null for a page tab.
  final String? glaze;

  /// The theme page ([ThemeWidgetsSpec.pages]) this tab shows, or null.
  final String? page;

  /// A key of the theme's strings, or the label itself; null keeps Glaze's.
  final String? label;

  /// A `GlazeIcon` name; null keeps Glaze's icon (a page tab gets a dot).
  final String? icon;

  const ThemeTab({this.glaze, this.page, this.label, this.icon});

  factory ThemeTab._fromClean(Map<String, dynamic> json) => ThemeTab(
    glaze: json['glaze'] as String?,
    page: json['page'] as String?,
    label: json['label'] as String?,
    icon: json['icon'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'glaze': ?glaze,
    'page': ?page,
    'label': ?label,
    'icon': ?icon,
  };

  @override
  bool operator ==(Object other) =>
      other is ThemeTab &&
      other.glaze == glaze &&
      other.page == page &&
      other.label == label &&
      other.icon == icon;

  @override
  int get hashCode => Object.hash(glaze, page, label, icon);
}
