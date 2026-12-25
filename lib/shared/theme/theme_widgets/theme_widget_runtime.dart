import 'package:flutter/widgets.dart';
import 'package:rfw/formats.dart' show parseLibraryFile;
import 'package:rfw/rfw.dart';

import '../../../core/diagnostics/app_log.dart';
import 'glaze_widget_catalog.dart';
import 'theme_widgets_spec.dart';

/// Where a theme's own widgets live in the [Runtime].
const kThemeLibrary = LibraryName(<String>['theme']);

/// The libraries Glaze offers a theme's widgets, by the name they import.
///
/// - `core.widgets`: rfw's layout, text, gesture and animation widgets.
/// - `core.material`: rfw's Material widgets (Scaffold, AppBar, buttons…).
/// - `glaze`: Glaze's own building blocks and Glaze's screens to embed
///   (glaze_widget_catalog.dart).
const kCoreWidgetsLibrary = LibraryName(<String>['core', 'widgets']);
const kCoreMaterialLibrary = LibraryName(<String>['core', 'material']);
const kGlazeLibrary = LibraryName(<String>['glaze']);

/// A theme's widgets, parsed and ready to draw: one [Runtime] per widget
/// source, shared by every screen that draws from it.
class ThemeWidgetRuntime {
  ThemeWidgetRuntime._(this.runtime, this.widgetNames, this.error);

  /// Null when the source did not parse ([error] says why).
  final Runtime? runtime;

  /// Widgets the source declares.
  final Set<String> widgetNames;

  /// Why the source could not be used, for the theme editor and the log.
  final String? error;

  bool has(String? name) =>
      runtime != null && name != null && widgetNames.contains(name);

  /// The parsed runtime for [spec], built once per source.
  static ThemeWidgetRuntime? of(ThemeWidgetsSpec spec) {
    if (spec.isEmpty) return null;
    final hit = _cache[spec.source];
    if (hit != null) return hit;
    final built = _build(spec.source);
    // A theme or two is in use at a time; keep the last few.
    if (_cache.length >= 4) _cache.remove(_cache.keys.first);
    return _cache[spec.source] = built;
  }

  static final _cache = <String, ThemeWidgetRuntime>{};

  static ThemeWidgetRuntime _build(String source) {
    try {
      final library = parseLibraryFile(source, sourceIdentifier: 'theme');
      final runtime = Runtime()
        ..update(kCoreWidgetsLibrary, safeCoreWidgets())
        ..update(kCoreMaterialLibrary, createMaterialWidgets())
        ..update(kGlazeLibrary, createGlazeWidgets())
        ..update(kThemeLibrary, library);
      return ThemeWidgetRuntime._(runtime, {
        for (final w in library.widgets) w.name,
      }, null);
    } catch (error) {
      AppLog.warn('Theme widgets did not parse: $error');
      return ThemeWidgetRuntime._(null, const {}, error.toString());
    }
  }

  /// The name rfw draws [name] by.
  static FullyQualifiedWidgetName widget(String name) =>
      FullyQualifiedWidgetName(kThemeLibrary, name);
}

/// rfw's core widgets, with `Image` limited to what a theme bundles (a
/// `data:` URI) or the app's own assets: a theme's widgets never load from
/// the network or the disk.
LocalWidgetLibrary safeCoreWidgets() {
  final widgets = Map<String, LocalWidgetBuilder>.of(
    createCoreWidgets().widgets,
  );
  widgets['Image'] = (context, source) {
    final image = themeImageProvider(source.v<String>(['source']));
    if (image == null) return const SizedBox.shrink();
    return Image(
      image: image,
      width: source.v<double>(['width']),
      height: source.v<double>(['height']),
      fit: ArgumentDecoders.enumValue<BoxFit>(BoxFit.values, source, ['fit']),
      semanticLabel: source.v<String>(['semanticLabel']),
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  };
  return LocalWidgetLibrary(widgets);
}
