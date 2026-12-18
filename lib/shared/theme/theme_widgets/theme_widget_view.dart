import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rfw/rfw.dart';

import '../../../core/diagnostics/app_log.dart';
import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/studio_feature_provider.dart';
import '../../../features/personas/persona_list_provider.dart';
import '../../../features/presets/preset_list_provider.dart';
import '../../shell/nav_height_provider.dart';
import '../../shell/shell_header_provider.dart';
import '../../shell/shell_tabs.dart';
import '../../widgets/glaze_scaffold.dart';
import '../app_layout.dart';
import '../screen_style.dart';
import '../theme_preset.dart';
import '../theme_provider.dart';
import 'glaze_widget_catalog.dart';
import 'theme_widget_data.dart';
import 'theme_widget_runtime.dart';

/// The route of the theme's own pages: `/t/<page>` draws `pages[page]`.
const kThemePageRoute = '/t/:page';

/// Draws the theme's widget [widgetName] with the app's data, and answers its
/// events.
///
/// Data (`data.` in rfw): `characters`, `chats`, `presets` and `personas`
/// (theme_widget_data.dart), `theme` (colours), `route`, `screen`,
/// `strings` (the theme's own, in the user's language), `inputs` (each
/// field's text by its id), `matches` (the lists above filtered by each
/// field) and whatever the caller adds in [extra].
///
/// Events (`event 'name' { ... }`):
/// - `go {to}` / `push {to}`: open an app route (`/characters`, `/t/setup`,
///   `/chat/<id>`). Only paths inside the app; anything else is ignored.
/// - `back {}`: close this page.
/// - `openChat {characterId, session?}`: open a character's chat.
/// - `selectPreset {id}`: use that prompt preset (turns Studio off, as the
///   preset list does).
/// - `selectPersona {id}`: make that persona the global one; no `id`
///   clears it.
/// - `clearInput {id}`: empty a field.
/// - anything [onEvent] takes (chrome slots: `selectTab {index}`).
class ThemeWidgetView extends ConsumerStatefulWidget {
  const ThemeWidgetView({
    super.key,
    required this.runtime,
    required this.widgetName,
    required this.original,
    this.extra = const <String, Object>{},
    this.onEvent,
  });

  final ThemeWidgetRuntime runtime;
  final String widgetName;

  /// What the widget draws over, for its `Original`.
  final Widget original;
  final DynamicMap extra;

  /// Takes an event before the common ones; returns whether it did.
  final bool Function(String name, DynamicMap args)? onEvent;

  @override
  ConsumerState<ThemeWidgetView> createState() => _ThemeWidgetViewState();
}

class _ThemeWidgetViewState extends ConsumerState<ThemeWidgetView> {
  final _content = DynamicContent();
  final _last = <String, Object>{};

  /// The theme's fields' text by id (glaze_widget_catalog.dart).
  final _inputs = <String, String>{};

  /// Bumped to rebuild fields after [_inputs] changed from outside them.
  int _inputsEpoch = 0;

  void _onInput(String id, String text) {
    if (!mounted || _inputs[id] == text) return;
    setState(() => _inputs[id] = text);
  }

  /// Hands [value] to the widget under [key] when it changed: rfw rebuilds
  /// what reads a key on every update.
  void _put(String key, Object value) {
    final old = _last[key];
    if (old != null && (identical(old, value) || _same(old, value))) return;
    _last[key] = value;
    _content.update(key, value);
  }

  static bool _same(Object a, Object b) =>
      a is Map || a is List ? false : a == b;

  @override
  Widget build(BuildContext context) {
    final spec = ref.watch(
      themeProvider.select((s) => s.activePreset.appLayoutValue.widgets),
    );
    final library = ref.watch(themeWidgetLibraryDataProvider);
    final locale = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    _put('characters', library['characters']!);
    _put('chats', library['chats']!);
    _put('presets', library['presets']!);
    _put('personas', library['personas']!);
    _put('inputs', <String, Object>{..._inputs});
    _put('matches', <String, Object>{
      for (final e in _inputs.entries)
        e.key: themeWidgetMatches(library, e.value),
    });
    _put('strings', <String, Object>{...spec.stringsFor(locale)});
    _put('theme', themeWidgetColors(Theme.of(context)));
    _put('route', themeWidgetRoute(context));
    _put('screen', <String, Object?>{
      ...themeWidgetScreen(context),
      'navHeight': ref.watch(navHeightProvider),
    });
    for (final e in widget.extra.entries) {
      final value = e.value;
      if (value != null) _put(e.key, value);
    }
    return ThemeOriginal(
      original: widget.original,
      child: ThemeInputs(
        key: ValueKey(_inputsEpoch),
        values: _inputs,
        onInput: _onInput,
        child: RemoteWidget(
          runtime: widget.runtime.runtime!,
          widget: ThemeWidgetRuntime.widget(widget.widgetName),
          data: _content,
          onEvent: _onEvent,
        ),
      ),
    );
  }

  void _onEvent(String name, DynamicMap args) {
    if (widget.onEvent?.call(name, args) ?? false) return;
    switch (name) {
      case 'go':
        final to = appRouteOrNull(args['to']);
        if (to != null) context.go(to);
      case 'push':
        final to = appRouteOrNull(args['to']);
        if (to != null) context.push(to);
      case 'back':
        Navigator.of(context).maybePop();
      case 'openChat':
        final id = args['characterId'];
        if (id is! String || id.isEmpty) return;
        final session = args['session'];
        context.push(
          Uri(
            path: '/chat/${Uri.encodeComponent(id)}',
            queryParameters: session is int ? {'session': '$session'} : null,
          ).toString(),
        );
      case 'selectPreset':
        final id = args['id'];
        final presets = ref.read(presetListProvider).value ?? const [];
        if (id is! String || !presets.any((p) => p.id == id)) return;
        setActivePreset(ref, id);
        // As the preset list: a plain preset turns Studio off.
        ref.read(studioFeatureEnabledProvider.notifier).setEnabled(false);
      case 'selectPersona':
        final id = args['id'];
        final personas = ref.read(personaListProvider).value ?? const [];
        if (id == null) {
          setActivePersona(ref, null);
        } else if (id is String && personas.any((p) => p.id == id)) {
          setActivePersona(ref, id);
        }
      case 'clearInput':
        final id = args['id'];
        if (id is! String || !_inputs.containsKey(id)) return;
        setState(() {
          _inputs[id] = '';
          _inputsEpoch++;
        });
      default:
        AppLog.info('Theme widget event "$name" has no handler');
    }
  }
}

/// [raw] when it is a path inside the app (`/…`, no scheme or host), else
/// null: a theme's widgets navigate the app, never out of it.
String? appRouteOrNull(Object? raw) {
  if (raw is! String || raw.length > 512) return null;
  if (!raw.startsWith('/') || raw.startsWith('//')) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
  return raw;
}

/// Draws the theme's widget for the route this sits in, if its theme gives
/// that route one (`layout.app.screens[route].widget`, or `pages[name]` on
/// [kThemePageRoute], or the page of a theme tab at `/tab/<n>`); [child],
/// Glaze's own screen, otherwise.
///
/// The router wraps every page in one, so any screen can be replaced and the
/// widget can still embed it with `Original`.
class ThemeScreen extends ConsumerWidget {
  const ThemeScreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(
      themeProvider.select((s) => s.activePreset.appLayoutValue),
    );
    if (layout.widgets.isEmpty) return child;
    final GoRouterState state;
    try {
      state = GoRouterState.of(context);
    } on GoError {
      return child;
    }
    final route = state.fullPath ?? '';
    final name = switch (route) {
      kThemePageRoute => layout.widgets.pages[state.pathParameters['page']],
      _ when route.startsWith('/tab/') => _tabPageWidget(layout, route),
      _ => layout.screens[route]?.widget,
    };
    final runtime = ThemeWidgetRuntime.of(layout.widgets);
    if (runtime == null || !runtime.has(name)) return child;
    return ScreenStyleScope(
      screen: route,
      child: Material(
        type: MaterialType.transparency,
        child: ThemeWidgetView(
          runtime: runtime,
          widgetName: name!,
          original: child,
        ),
      ),
    );
  }
}

/// The widget of the theme page tab at [route] (`/tab/<n>`).
String? _tabPageWidget(GlazeAppLayout layout, String route) {
  final branch = shellBranchForLocation(route);
  if (branch == null) return null;
  final page = themeTabPage(layout.widgets, branch);
  return page == null ? null : layout.widgets.pages[page];
}

/// Draws the theme's widget for chrome [slot] ([kThemeSlots]) in place of
/// [child], or [child] when the theme has none.
class ThemeSlot extends ConsumerWidget {
  const ThemeSlot({
    super.key,
    required this.slot,
    required this.child,
    this.extra = const <String, Object>{},
    this.onEvent,
  });

  final String slot;
  final Widget child;
  final DynamicMap extra;
  final bool Function(String name, DynamicMap args)? onEvent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = ref.watch(
      themeProvider.select((s) => s.activePreset.appLayoutValue.widgets),
    );
    final name = spec.slots[slot];
    if (name == null) return child;
    final runtime = ThemeWidgetRuntime.of(spec);
    if (runtime == null || !runtime.has(name)) return child;
    return Material(
      type: MaterialType.transparency,
      child: ThemeWidgetView(
        runtime: runtime,
        widgetName: name,
        original: child,
        extra: extra,
        onEvent: onEvent,
      ),
    );
  }
}

/// What `/t/<page>` shows when the active theme has no such page: an empty
/// screen with a way back.
class MissingThemePage extends StatelessWidget {
  const MissingThemePage({super.key});

  @override
  Widget build(BuildContext context) =>
      const GlazeScaffold(body: SizedBox.shrink());
}
