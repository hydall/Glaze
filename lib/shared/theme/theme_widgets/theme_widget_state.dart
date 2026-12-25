import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme_preset.dart';
import '../theme_provider.dart';

/// The active theme's own state, as its widgets read it (`data.vars`): the
/// theme's starting values (`state` in its widgets spec) with whatever its
/// `set` and `toggle` events changed since.
///
/// Shared by every screen and sheet the theme draws, so a sort picked in a
/// sheet shows on the screen behind it. Kept in memory for the session and
/// back to the starting values when the theme changes.
final themeWidgetVarsProvider =
    NotifierProvider<ThemeWidgetVars, Map<String, Object>>(ThemeWidgetVars.new);

class ThemeWidgetVars extends Notifier<Map<String, Object>> {
  /// Most values a theme keeps.
  static const maxValues = 128;

  @override
  Map<String, Object> build() {
    final defaults = ref.watch(
      themeProvider.select((s) => s.activePreset.appLayoutValue.widgets.state),
    );
    return Map.unmodifiable(defaults);
  }

  /// Sets each of [values]; a null value puts the starting one back.
  void setAll(Map<String, Object?> values) {
    final defaults = ref
        .read(themeProvider)
        .activePreset
        .appLayoutValue
        .widgets
        .state;
    final next = {...state};
    for (final e in values.entries) {
      final key = e.key;
      final value = e.value;
      if (value == null) {
        final initial = defaults[key];
        if (initial == null) {
          next.remove(key);
        } else {
          next[key] = initial;
        }
      } else if (isThemeVarValue(value) &&
          (next.containsKey(key) || next.length < maxValues)) {
        next[key] = value;
      }
    }
    state = Map.unmodifiable(next);
  }

  /// Moves [key] to the value after its current one in [cycle], or flips it
  /// between true and false when [cycle] is empty.
  void toggle(String key, [List<Object> cycle = const []]) {
    final current = state[key];
    if (cycle.isEmpty) {
      setAll({key: current != true});
      return;
    }
    final at = cycle.indexOf(current ?? cycle.last);
    setAll({key: cycle[(at + 1) % cycle.length]});
  }
}

/// What a theme may keep in its state: strings up to 200 characters,
/// finite numbers and booleans.
bool isThemeVarValue(Object? value) =>
    value is bool ||
    (value is num && value.isFinite) ||
    (value is String && value.length <= 200);
