import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/state/character_folder_provider.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/features/menu/more_entries.dart';
import 'package:glaze_flutter/features/settings/app_settings_provider.dart';
import 'package:glaze_flutter/features/tools/tools_screen.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_view.dart';
import 'package:glaze_flutter/shared/widgets/glass_surface.dart';
import 'package:glaze_flutter/shared/widgets/menu_group.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _source = '''
import core.widgets;
import glaze;

widget More = Column(children: [
  TextField(id: "more", hint: "search"),
  IfEmpty(
    value: data.inputs.more,
    then: Text(text: "idle", textDirection: "ltr"),
    otherwise: Text(text: "typing", textDirection: "ltr"),
  ),
  Expanded(child: MoreSearch(
    query: data.inputs.more,
    child: ListView(children: [
      MoreGroup(header: "Help", ids: ["about", "no-such-entry", "glossary"]),
      MoreGroup(header: "Nothing", ids: ["no-such-entry"]),
    ]),
  )),
]);
''';

class _Characters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [];
}

class _Chats extends ChatHistoryNotifier {
  @override
  Future<List<ChatSessionInfo>> build() async => const [];
}

class _StubSettings extends AppSettingsNotifier {
  @override
  Future<AppSettings> build() async => const AppSettings();
}

Future<void> _pump(WidgetTester tester, Map<String, dynamic> layout) async {
  SharedPreferences.setMockInitialValues({});
  final preset = ThemePreset(
    id: 't',
    name: 't',
    appLayout: GlazeAppLayout.sanitize(layout),
  );
  final notifier = ThemeNotifier(
    storageFactory: () => Completer<ThemePresetStore>().future,
  );
  // ignore: invalid_use_of_protected_member
  notifier.state = ThemeSettings(activePreset: preset);
  final router = GoRouter(
    initialLocation: '/menu',
    routes: [
      GoRoute(
        path: '/menu',
        builder: (_, _) => const ThemeScreen(child: Text('glaze')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => notifier),
        appSettingsProvider.overrideWith(_StubSettings.new),
        charactersProvider.overrideWith(_Characters.new),
        chatHistoryProvider.overrideWith(_Chats.new),
        variantGroupStatsProvider.overrideWith((ref) => Stream.value(const {})),
        characterFoldersProvider.overrideWith((ref) => Stream.value(const [])),
        folderMembershipsProvider.overrideWith(
          (ref) => Stream.value(FolderMemberships.empty),
        ),
        toolsActivePersonaProvider.overrideWithValue(null),
        toolsPersonaAvatarProvider.overrideWith((ref) async => null),
        toolsActivePresetProvider.overrideWithValue(null),
      ],
      child: MaterialApp.router(
        theme: AppTheme.dark(preset),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('every More entry id is known', () {
    expect(kMoreEntryIds.toSet().length, kMoreEntryIds.length);
    expect(kMoreEntryIds, containsAll(['personas', 'settings', 'about']));
  });

  testWidgets('a theme lays out the More tab from Glaze entries', (
    tester,
  ) async {
    await _pump(tester, {
      'widgets': _source,
      'screens': {
        '/menu': {'widget': 'More'},
      },
    });
    expect(find.text('idle'), findsOneWidget);
    // Unknown ids are dropped, in the theme's order; an empty group is gone.
    expect(find.text('Help'), findsOneWidget);
    expect(find.text('Nothing'), findsNothing);
    final labels = tester
        .widgetList<MenuItem>(find.byType(MenuItem))
        .map((i) => i.label)
        .toList();
    expect(labels, ['menu_about', 'menu_glossary']);

    await tester.enterText(find.byType(TextField), 'glossary');
    await tester.pumpAndSettle();
    expect(find.text('typing'), findsOneWidget);
    // The hits replace the groups.
    expect(find.text('Help'), findsNothing);
    expect(find.text('menu_glossary'), findsOneWidget);
  });

  testWidgets('groups: quiet drops the cards', (tester) async {
    Future<void> group(Map<String, dynamic> layout) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(
            ThemePreset(id: 'q', name: 'q', appLayout: layout),
          ),
          home: Scaffold(
            body: MenuGroup(
              header: 'Group',
              items: [
                MenuItem(label: 'One', icon: Icons.star, onTap: () {}),
                MenuItem(label: 'Two', icon: Icons.star, onTap: () {}),
              ],
            ),
          ),
        ),
      ),
    );

    await group(const {'groups': 'quiet'});
    expect(find.byType(GlassSurface), findsNothing);
    // A hairline under every row but the last.
    expect(
      find.ancestor(
        of: find.text('One'),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      ),
      findsOneWidget,
    );

    await group(const {});
    await tester.pumpAndSettle();
    expect(find.byType(GlassSurface), findsOneWidget);
  });
}
