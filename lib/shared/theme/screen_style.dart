import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app_layout.dart';
import 'app_theme.dart';
import 'theme_preset.dart';
import 'theme_provider.dart';

/// Per-screen styling: draws [child] with the overrides the active theme gives
/// its screen in `layout.app.screens` (see [GlazeAppLayout.screens]).
///
/// A screen is named by its route pattern — `/characters`, `/menu/settings`,
/// `/chat/:charId` — read from the route the widget sits in, or passed as
/// [screen]. With no entry for it, [child] is returned as is, so the common
/// case costs one map lookup.
///
/// The override is a theme of its own for the subtree: the merged preset's
/// colours, panel opacity and switches, built the way the app builds its
/// theme. Fonts are app-wide: the subtree keeps the app's font family.
/// Widgets that read look values off the preset rather than the [Theme]
/// (glass panels) see the merged one through [ScreenPreset].
///
/// [GlazeScaffold] wraps every screen in one, so a screen needs nothing more.
class ScreenStyleScope extends ConsumerWidget {
  const ScreenStyleScope({super.key, this.screen, required this.child});

  /// The screen's route pattern; null reads it from the enclosing route.
  final String? screen;
  final Widget child;

  /// [context]'s route pattern, or null outside a GoRouter route.
  static String? routeOf(BuildContext context) {
    try {
      return GoRouterState.of(context).fullPath;
    } on GoError {
      return null;
    }
  }

  /// A scope for whatever screen the app's router shows: wraps the tab shell,
  /// whose tab pages have no [GlazeScaffold] of their own.
  static Widget router({required Widget child}) =>
      _RouterScreenStyleScope(child: child);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (GlazeAppLayout.of(context).screens.isEmpty) return child;
    final route = screen ?? routeOf(context) ?? '';
    // Styles never stack: each screen starts from the theme itself, not from
    // an outer screen's override.
    final themePreset = ref.watch(themeProvider.select((s) => s.activePreset));
    final layout = themePreset.appLayoutValue;
    final style = layout.screens[route];
    final outer = Theme.of(context);
    // The same two widgets whether this screen is styled or not, so moving
    // between a styled and a plain route never remounts what is below.
    if (style == null) {
      return Theme(
        data: outer,
        child: ScreenPreset(
          preset: ScreenPreset.maybeOf(context),
          route: route,
          child: child,
        ),
      );
    }
    final preset = mergeScreenPreset(themePreset, style);
    final isDark =
        preset.brightnessOn(MediaQuery.platformBrightnessOf(context)) ==
        Brightness.dark;
    final data = _themeFor(
      preset: preset,
      layout: layout.forScreen(style),
      isDark: isDark,
      fontFamily: outer.textTheme.bodyMedium?.fontFamily,
      dynamicScheme: preset.isMaterialYou ? outer.colorScheme : null,
    );
    return Theme(
      data: data,
      child: ScreenPreset(preset: preset, route: route, child: child),
    );
  }

  /// Built themes by what they were built from: every scaffold on a styled
  /// screen asks, and building a [ThemeData] is not cheap.
  static final _cache = <Object, ThemeData>{};

  static ThemeData _themeFor({
    required ThemePreset preset,
    required GlazeAppLayout layout,
    required bool isDark,
    required String? fontFamily,
    required ColorScheme? dynamicScheme,
  }) {
    final key = (preset, layout, isDark, fontFamily, dynamicScheme);
    final hit = _cache[key];
    if (hit != null) return hit;
    final build = isDark ? AppTheme.dark : AppTheme.light;
    final data = build(
      preset,
      fontFamily: fontFamily,
      dynamicScheme: dynamicScheme,
    );
    final themed = data.copyWith(
      extensions: [...data.extensions.values, layout],
    );
    if (_cache.length >= 16) _cache.remove(_cache.keys.first);
    return _cache[key] = themed;
  }
}

class _RouterScreenStyleScope extends StatelessWidget {
  const _RouterScreenStyleScope({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (GlazeAppLayout.of(context).screens.isEmpty) return child;
    final delegate = GoRouter.of(context).routerDelegate;
    return ListenableBuilder(
      listenable: delegate,
      builder: (context, child) => ScreenStyleScope(
        screen: delegate.currentConfiguration.fullPath,
        child: child!,
      ),
      child: child,
    );
  }
}

/// [base] with a screen's [GlazeScreenStyle.preset] values laid over it.
/// Values the preset cannot read are dropped, so a bad entry costs nothing.
ThemePreset mergeScreenPreset(ThemePreset base, GlazeScreenStyle style) {
  if (style.preset.isEmpty) return base;
  try {
    return ThemePreset.fromJson({...base.toJson(), ...style.preset});
  } catch (_) {
    return base;
  }
}

/// The preset a screen is drawn with, when its theme styles it apart from the
/// rest of the app. Widgets that take look values off the active preset ask
/// here first: `ScreenPreset.maybeOf(context) ?? activePreset`.
class ScreenPreset extends InheritedWidget {
  const ScreenPreset({
    super.key,
    required this.preset,
    required this.route,
    required super.child,
  });

  /// Null when the screen is not styled apart: the active preset applies.
  final ThemePreset? preset;

  /// The route pattern this preset belongs to.
  final String route;

  static ThemePreset? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScreenPreset>()?.preset;

  @override
  bool updateShouldNotify(ScreenPreset oldWidget) =>
      oldWidget.preset != preset || oldWidget.route != route;
}
