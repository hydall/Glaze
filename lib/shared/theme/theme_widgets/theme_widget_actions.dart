import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/character_folder_provider.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/state/studio_feature_provider.dart';
import '../../../features/catalog/widgets/widgets.dart';
import '../../../features/character_list/character_editor_screen.dart';
import '../../../features/character_list/character_selection_provider.dart';
import '../../../features/character_list/character_update_from_file_helper.dart';
import '../../../features/character_list/library_actions.dart';
import '../../../features/character_list/widgets/character_variations_sheet.dart';
import '../../../features/personas/persona_list_provider.dart';
import '../../../features/presets/preset_list_provider.dart';
import '../../widgets/glaze_bottom_sheet.dart';
import '../../widgets/glaze_toast.dart';
import '../theme_preset.dart';
import '../theme_provider.dart';
import 'glaze_widget_catalog.dart';
import 'theme_character_actions.dart';
import 'theme_widget_runtime.dart';
import 'theme_widget_state.dart';
import 'theme_widget_view.dart';

/// What a theme's widget can ask Glaze to do, by event name. Each takes the
/// event's arguments; ids name the user's own things, and anything that does
/// not name one is ignored.
///
/// Navigation:
/// - `go {to, params?, query?}` / `push {…}`: open an app route. `:name`
///   segments of `to` take `params.name`; `query` adds query parameters.
///   Only paths inside the app.
/// - `back {}`: close this page or sheet.
/// - `openChat {characterId, session?}`: open a character's chat.
///
/// The theme's own state (`data.vars`, theme_widget_state.dart):
/// - `set {key, value}` or `set {values: {key: value, …}}`; a null value puts
///   the starting one back.
/// - `toggle {key, values?}`: flips a boolean, or steps through `values`.
///
/// Sheets:
/// - `menu {title?, items: [{label, icon?, danger?, event, args?}]}`: a
///   Glaze menu sheet; picking an item closes it and fires its event.
/// - `sheet {widget, title?}`: the theme's widget `widget` in a Glaze sheet.
/// - `toast {text}`.
/// - `do {events: [{event, args?}, …]}`: several events in order; what the
///   widget adds to `do` (a `value`) goes on to each.
///
/// Library:
/// - `openCharacter {id}`: as a tap on a library card (a variation group asks
///   which variation first). `openRandom {ids}` opens one of `ids` at random.
/// - `editCharacter {id}`, `characterVariations {id}`, `updateFromFile {id}`.
/// - `addCharacter`, `createCharacter`, `importCharacter`, `importUrl`.
/// - `createFolder`, `renameFolder {id}`, `deleteFolder {id}`.
/// - On `ids` (or one `id`): `toggleFavorite`, `addToFolder`,
///   `removeFromFolder {folder}`, `exportCharacters`, `hideCharacters`,
///   `deleteCharacters` (asks first), `characterActions` (Glaze's menu for a
///   selection).
/// - Selection: `select {id}` toggles one, `selectOnly {ids}` replaces it,
///   `clearSelection`.
///
/// Setup: `selectPreset {id}`, `selectPersona {id}` (no id clears it).
///
/// One character (its art, gallery, chats): ThemeCharacterActions.
class ThemeWidgetActions {
  ThemeWidgetActions(this.context, this.ref, {required this.dispatch});

  final BuildContext context;
  final WidgetRef ref;

  /// Fires an event as if the widget had: a menu item's.
  final void Function(String name, DynamicMap args) dispatch;

  /// Runs [name]; false when it is not one of these.
  bool handle(String name, DynamicMap args) {
    switch (name) {
      case 'go':
        final to = themeRoute(args);
        if (to != null) context.go(to);
      case 'push':
        final to = themeRoute(args);
        if (to != null) context.push(to);
      case 'back':
        Navigator.of(context).maybePop();
      case 'openChat':
        final id = args['characterId'];
        if (id is! String || id.isEmpty) return true;
        final session = args['session'];
        context.push(
          Uri(
            path: '/chat/${Uri.encodeComponent(id)}',
            queryParameters: session is int ? {'session': '$session'} : null,
          ).toString(),
        );
      case 'set':
        final values = args['values'];
        final key = args['key'];
        ref
            .read(themeWidgetVarsProvider.notifier)
            .setAll(
              values is Map
                  ? {
                      for (final e in values.entries)
                        if (e.key is String) e.key as String: e.value,
                    }
                  : {if (key is String) key: args['value']},
            );
      case 'toggle':
        final key = args['key'];
        final values = args['values'];
        if (key is! String) return true;
        ref.read(themeWidgetVarsProvider.notifier).toggle(key, [
          if (values is List)
            for (final v in values)
              if (v is Object && isThemeVarValue(v)) v,
        ]);
      case 'do':
        final events = args['events'];
        if (events is! List) return true;
        for (final e in events.take(16)) {
          if (e is! Map || e['event'] is! String || e['event'] == 'do') {
            continue;
          }
          // What the widget added to `do` (a field's `value`) goes on to
          // each event that does not set it itself.
          dispatch(e['event'] as String, {
            for (final a in args.entries)
              if (a.key != 'events') a.key: a.value,
            ..._stringKeyed(e['args']),
          });
        }
      case 'menu':
        _menu(args);
      case 'sheet':
        _sheet(args);
      case 'toast':
        final text = args['text'];
        if (text is String && text.isNotEmpty) GlazeToast.show(context, text);
      case 'selectPreset':
        final id = args['id'];
        final presets = ref.read(presetListProvider).value ?? const [];
        if (id is! String || !presets.any((p) => p.id == id)) return true;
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
      default:
        return _library(name, args);
    }
    return true;
  }

  bool _library(String name, DynamicMap args) {
    final id = _id(args['id']);
    final ids = _ids(args);
    switch (name) {
      case 'openCharacter':
        if (id != null) openLibraryCharacter(context, ref, id);
      case 'openRandom':
        if (ids.isEmpty) return true;
        final pick = ids.elementAt(Random().nextInt(ids.length));
        openLibraryCharacter(context, ref, pick);
      case 'editCharacter':
        if (id != null) openCharacterEditor(context, id);
      case 'characterVariations':
        final c = id == null ? null : ref.read(characterByIdProvider(id));
        if (c == null) return true;
        showCharacterVariationsSheet(
          context,
          groupId: c.variantGroupId.isEmpty ? c.id : c.variantGroupId,
          sourceId: c.id,
        );
      case 'updateFromFile':
        final c = id == null ? null : ref.read(characterByIdProvider(id));
        if (c != null) updateCharacterFromFile(context, ref, c);
      case 'addCharacter':
        showAddCharacterSheet(context, ref);
      case 'createCharacter':
        openCharacterCreator(context);
      case 'importCharacter':
        importCharacterFiles(context, ref);
      case 'importUrl':
        GlazeBottomSheet.show<void>(
          context,
          title: 'action_import_janitor'.tr(),
          child: const ImportUrlDialog(),
        );
      case 'createFolder':
        promptCreateCharacterFolder(context, ref);
      case 'renameFolder':
        final folder = _folder(id);
        if (folder != null) {
          promptRenameCharacterFolder(context, ref, folder.$1, folder.$2);
        }
      case 'deleteFolder':
        final folder = _folder(id);
        if (folder != null) {
          confirmDeleteCharacterFolder(context, ref, folder.$1);
        }
      case 'toggleFavorite':
        if (ids.isNotEmpty) toggleCharactersFavorite(ref, ids);
      case 'addToFolder':
        if (ids.isNotEmpty) showAddCharactersToFolder(context, ref, ids);
      case 'removeFromFolder':
        final folder = _folder(_id(args['folder']));
        if (folder != null && ids.isNotEmpty) {
          removeCharactersFromFolder(ref, folder.$1, ids);
        }
      case 'exportCharacters':
        if (ids.isNotEmpty) showCharacterExportFormats(context, ref, ids);
      case 'hideCharacters':
        if (ids.isNotEmpty) hideCharacters(context, ref, ids);
      case 'deleteCharacters':
        if (ids.isNotEmpty) confirmDeleteCharacters(context, ref, ids);
      case 'characterActions':
        if (ids.isNotEmpty) showCharacterSelectionActions(context, ref, ids);
      case 'select':
        if (id != null) {
          ref.read(characterSelectionProvider.notifier).toggle(id);
        }
      case 'selectOnly':
        ref.read(characterSelectionProvider.notifier).replace(ids);
      case 'clearSelection':
        ref.read(characterSelectionProvider.notifier).clear();
      default:
        return ThemeCharacterActions(context, ref).handle(name, args);
    }
    return true;
  }

  static DynamicMap _stringKeyed(Object? raw) => raw is Map
      ? <String, Object?>{
          for (final e in raw.entries)
            if (e.key is String) e.key as String: e.value,
        }
      : const <String, Object?>{};

  /// [raw] when it names a character of the user's.
  String? _id(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return raw;
  }

  /// The user's characters among `args.ids` (or `args.id`).
  Set<String> _ids(DynamicMap args) {
    final raw = args['ids'];
    final wanted = <String>{
      if (raw is List)
        for (final v in raw)
          if (v is String && v.isNotEmpty) v,
      if (args['id'] case final String one when one.isNotEmpty) one,
    };
    if (wanted.isEmpty) return const {};
    final all = ref.read(charactersProvider).value ?? const [];
    return {
      for (final c in all)
        if (wanted.contains(c.id)) c.id,
    };
  }

  /// The user's folder [id] as (id, name), or null.
  (String, String)? _folder(String? id) {
    if (id == null) return null;
    final folders = ref.read(characterFoldersProvider).value ?? const [];
    final f = folders.where((f) => f.id == id).firstOrNull;
    return f == null ? null : (f.id, f.name);
  }

  void _menu(DynamicMap args) {
    final raw = args['items'];
    if (raw is! List) return;
    final title = args['title'];
    final items = <BottomSheetItem>[
      for (final item in raw.take(24))
        if (item is Map &&
            item['label'] is String &&
            item['event'] is String &&
            item['event'] != 'menu')
          BottomSheetItem(
            label: item['label'] as String,
            icon: glazeIconNamed(item['icon'] as String?),
            isDestructive: item['danger'] == true,
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              dispatch(item['event'] as String, _stringKeyed(item['args']));
            },
          ),
    ];
    if (items.isEmpty) return;
    GlazeBottomSheet.show<void>(
      context,
      title: title is String && title.isNotEmpty ? title : null,
      items: items,
    );
  }

  void _sheet(DynamicMap args) {
    final name = args['widget'];
    if (name is! String) return;
    final spec = ref.read(themeProvider).activePreset.appLayoutValue.widgets;
    final runtime = ThemeWidgetRuntime.of(spec);
    if (runtime == null || !runtime.has(name)) return;
    final title = args['title'];
    GlazeBottomSheet.show<void>(
      context,
      title: title is String && title.isNotEmpty ? title : null,
      child: Material(
        type: MaterialType.transparency,
        child: ThemeWidgetView(
          runtime: runtime,
          widgetName: name,
          original: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// The app route an event's `to`, `params` and `query` name, or null when
/// it would leave the app.
String? themeRoute(DynamicMap args) {
  final to = appRouteOrNull(args['to']);
  if (to == null) return null;
  final params = args['params'];
  final query = args['query'];
  final uri = Uri.parse(to);
  final segments = [
    for (final s in uri.pathSegments)
      if (s.startsWith(':') && params is Map && params[s.substring(1)] != null)
        '${params[s.substring(1)]}'
      else
        s,
  ];
  final queryParameters = <String, String>{
    ...uri.queryParameters,
    if (query is Map)
      for (final e in query.entries)
        if (e.key is String && e.value != null) e.key as String: '${e.value}',
  };
  return appRouteOrNull(
    Uri(
      path: '/${segments.map(Uri.encodeComponent).join('/')}',
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    ).toString(),
  );
}
