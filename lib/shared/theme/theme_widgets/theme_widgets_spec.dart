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

  const ThemeWidgetsSpec({
    this.source = '',
    this.pages = const {},
    this.slots = const {},
    this.strings = const {},
  });

  static const empty = ThemeWidgetsSpec();

  bool get isEmpty => source.trim().isEmpty;

  /// Reads the theme-widget keys of a sanitized `layout.app` object.
  factory ThemeWidgetsSpec.fromJson(Map<String, dynamic> json) {
    final clean = sanitize(json);
    if (clean.isEmpty) return empty;
    return ThemeWidgetsSpec(
      source: clean['widgets'] as String? ?? '',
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
    return out;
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
      other.strings.length == strings.length &&
      strings.entries.every((e) => mapEquals(other.strings[e.key], e.value));

  @override
  int get hashCode =>
      Object.hash(source, jsonEncode(pages), jsonEncode(slots), strings.length);
}

/// Parts of Glaze's own chrome a theme may draw itself.
///
/// - `navBar`: the tab bar along the bottom of a phone held upright. Its
///   widget gets `data.tabs` (`index`, `label`, `active`) and fires
///   `selectTab` with `{index}`.
const kThemeSlots = {'navBar'};
