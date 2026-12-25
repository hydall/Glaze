import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/diagnostics/app_log.dart';
import '../app_layout.dart';
import 'glaze_widget_catalog.dart';
import 'theme_widget_actions.dart';
import 'theme_widget_data.dart';
import 'theme_widget_runtime.dart';
import 'theme_widget_state.dart';

/// Parts of the UI kit a theme may draw its own way everywhere at once
/// (`layout.app.elements`): the kit widget that asks for each, its data, parts
/// and events are listed in docs/THEME_LAYOUTS.md § Elements.
const kThemeElements = {
  'appBar',
  'group',
  'subheader',
  'row',
  'switchRow',
  'switch',
  'listItem',
  'button',
  'tabs',
  'error',
};

/// What a screen names in `screens[route].elements` to get Glaze's own look
/// back there.
const kGlazeElement = 'glaze';

typedef ThemeElementEvent = void Function(DynamicMap args);

/// A kit widget's hook for themes: draws the theme's widget for element
/// [name], or [classic] when the theme has none.
///
/// The theme's widget reads [data] as `data.element`, places what the caller
/// handed the kit widget with `Part(name: …)` ([parts]: a widget, or a list
/// of them) and fires [on]'s events. Anything else it fires is a common one
/// (`theme_widget_actions.dart`). `Original` is [classic].
///
/// The theme is read off [GlazeAppLayout], so without such a theme this costs
/// a map lookup and needs no provider. [data], [parts] and [on] are only
/// called when there is one.
class ThemeElement extends StatelessWidget {
  const ThemeElement({
    super.key,
    required this.name,
    required this.classic,
    required this.data,
    this.parts,
    this.on,
  });

  final String name;
  final WidgetBuilder classic;
  final Map<String, Object> Function() data;

  /// Part name to a [Widget] or a `List<Widget>`; null values are absent.
  final Map<String, Object?> Function()? parts;

  /// Event name to what it does; null when it cannot be done now.
  final Map<String, ThemeElementEvent?> Function()? on;

  /// Whether the theme draws element [name] at [context].
  static bool isThemed(BuildContext context, String name) =>
      _resolve(context, name) != null;

  static (ThemeWidgetRuntime, String)? _resolve(
    BuildContext context,
    String name,
  ) {
    final layout = GlazeAppLayout.of(context);
    final widget = layout.elements[name];
    if (widget == null || widget == kGlazeElement) return null;
    // The theme's own row may be built from Glaze's: that one is classic.
    if (_ElementScope.maybeOf(context)?.drawing.contains(name) ?? false) {
      return null;
    }
    final runtime = ThemeWidgetRuntime.of(layout.widgets);
    if (runtime == null || !runtime.has(widget)) return null;
    return (runtime, widget);
  }

  @override
  Widget build(BuildContext context) {
    final themed = _resolve(context, name);
    if (themed == null) return classic(context);
    final (runtime, widgetName) = themed;
    final outer = _Surroundings.of(context);
    final present = <String, Object>{
      for (final e in (parts?.call() ?? const <String, Object?>{}).entries)
        e.key: ?e.value,
    };
    return _ElementScope(
      parts: present,
      drawing: {...outer.drawing, name},
      outer: outer,
      child: ThemeOriginal(
        original: outer.around(Builder(builder: classic)),
        child: _ThemeElementView(
          runtime: runtime,
          widgetName: widgetName,
          data: <String, Object>{
            ...data(),
            // `Part`s there are, so a widget can leave room only for those.
            'has': <String, Object>{for (final p in present.keys) p: true},
            // Lists of parts, to place one by one.
            for (final e in present.entries)
              if (e.value case final List<Widget> list)
                e.key: <Object>[
                  for (var i = 0; i < list.length; i++)
                    <String, Object>{
                      'index': i,
                      'first': i == 0,
                      'last': i == list.length - 1,
                    },
                ],
          },
          on: on?.call() ?? const {},
        ),
      ),
    );
  }
}

/// What stood around an element before the theme drew it. The app's own
/// widgets the theme places inside go back to it, so a row in a themed group
/// is a themed row, and an outer `Original` or `Part` keeps its meaning.
class _Surroundings {
  const _Surroundings(this.scope, this.original);

  factory _Surroundings.of(BuildContext context) => _Surroundings(
    _ElementScope.maybeOf(context),
    context.dependOnInheritedWidgetOfExactType<ThemeOriginal>()?.original,
  );

  final _ElementScope? scope;
  final Widget? original;

  Set<String> get drawing => scope?.drawing ?? const {};

  Widget around(Widget child) => _ElementScope(
    parts: scope?.parts ?? const {},
    drawing: drawing,
    outer: scope?.outer,
    child: ThemeOriginal(
      original: original ?? const SizedBox.shrink(),
      child: child,
    ),
  );
}

class _ElementScope extends InheritedWidget {
  const _ElementScope({
    required this.parts,
    required this.drawing,
    required this.outer,
    required super.child,
  });

  final Map<String, Object> parts;

  /// Elements being drawn here, whose kit widgets are Glaze's own.
  final Set<String> drawing;
  final _Surroundings? outer;

  static _ElementScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ElementScope>();

  @override
  bool updateShouldNotify(_ElementScope oldWidget) =>
      !identical(oldWidget.parts, parts) ||
      !setEquals(oldWidget.drawing, drawing);

  static bool setEquals(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}

/// The `Part` of the `glaze` library: a piece the kit widget was handed. A
/// list of them is a column, or one of them with [index]. [size] and [color]
/// are for a part that is an icon.
class ThemePart extends StatelessWidget {
  const ThemePart({
    super.key,
    required this.name,
    this.index,
    this.size,
    this.color,
  });

  final String name;
  final int? index;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scope = _ElementScope.maybeOf(context);
    final part = scope?.parts[name];
    final at = index;
    final Widget piece;
    if (part is Widget) {
      piece = part;
    } else if (part is List<Widget>) {
      if (at != null) {
        if (at < 0 || at >= part.length) return const SizedBox.shrink();
        piece = part[at];
      } else {
        piece = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: part,
        );
      }
    } else {
      return const SizedBox.shrink();
    }
    final placed = scope!.outer?.around(piece) ?? piece;
    if (size == null && color == null) return placed;
    return IconTheme.merge(
      data: IconThemeData(size: size, color: color),
      child: placed,
    );
  }
}

/// Draws one element. Lighter than `ThemeWidgetView`, as a screen holds
/// dozens: no library lists, only the element's data, the theme's colours,
/// strings and state, and the screen.
class _ThemeElementView extends ConsumerStatefulWidget {
  const _ThemeElementView({
    required this.runtime,
    required this.widgetName,
    required this.data,
    required this.on,
  });

  final ThemeWidgetRuntime runtime;
  final String widgetName;
  final DynamicMap data;
  final Map<String, ThemeElementEvent?> on;

  @override
  ConsumerState<_ThemeElementView> createState() => _ThemeElementViewState();
}

class _ThemeElementViewState extends ConsumerState<_ThemeElementView> {
  final _content = DynamicContent();
  final _last = <String, Object>{};
  static const _equality = DeepCollectionEquality();

  void _put(String key, Object value) {
    if (_equality.equals(_last[key], value)) return;
    _last[key] = value;
    _content.update(key, value);
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final spec = GlazeAppLayout.of(context).widgets;
    _put('element', widget.data);
    _put('theme', themeWidgetColors(Theme.of(context)));
    _put('strings', <String, Object>{...spec.stringsFor(locale)});
    _put('vars', ref.watch(themeWidgetVarsProvider));
    _put('screen', themeWidgetScreen(context));
    return Material(
      type: MaterialType.transparency,
      child: RemoteWidget(
        runtime: widget.runtime.runtime!,
        widget: ThemeWidgetRuntime.widget(widget.widgetName),
        data: _content,
        onEvent: _onEvent,
      ),
    );
  }

  void _onEvent(String name, DynamicMap args) {
    if (widget.on.containsKey(name)) {
      widget.on[name]?.call(args);
      return;
    }
    final handled = ThemeWidgetActions(
      context,
      ref,
      dispatch: _onEvent,
    ).handle(name, args);
    if (!handled) AppLog.info('Theme element event "$name" has no handler');
  }
}
