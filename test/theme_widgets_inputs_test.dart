import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/state/character_folder_provider.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/models/preset.dart';
import 'package:glaze_flutter/core/state/active_selection_provider.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/features/personas/persona_list_provider.dart';
import 'package:glaze_flutter/features/presets/preset_list_provider.dart';
import 'package:glaze_flutter/shared/shell/shell_header_provider.dart';
import 'package:glaze_flutter/shared/shell/shell_tabs.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_data.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_view.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widgets_spec.dart';
import 'package:glaze_flutter/shared/widgets/glass_nav_bar.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _source = '''
import core.widgets;
import glaze;

widget Library = Column(children: [
  TextField(id: "q", hint: "find"),
  Text(text: ["typed ", data.inputs.q], textDirection: "ltr"),
  ...for c in data.matches.q.characters:
    Text(text: ["character ", c.name], textDirection: "ltr"),
  ...for p in data.personas:
    GestureDetector(
      onTap: event "selectPersona" { id: p.id },
      child: Text(text: ["persona ", p.name], textDirection: "ltr"),
    ),
  ...for p in data.presets:
    GestureDetector(
      onTap: event "selectPreset" { id: p.id },
      child: Text(text: ["preset ", p.name], textDirection: "ltr"),
    ),
]);

widget Setup = Text(text: "setup page", textDirection: "ltr");
''';

void main() {
  group('theme tabs', () {
    test('sanitize: each Glaze tab once, four page tabs, two or more', () {
      final clean = GlazeAppLayout.sanitize({
        'tabs': [
          {'glaze': 'chats'},
          {'glaze': 'chats'},
          {'page': 'a', 'label': 'A', 'icon': 'star'},
          {'glaze': 'nope'},
          {'page': 'b'},
          {'page': 'c'},
          {'page': 'd'},
          {'page': 'e'},
        ],
      });
      expect(clean['tabs'], [
        {'glaze': 'chats'},
        {'page': 'a', 'label': 'A', 'icon': 'star'},
        {'page': 'b'},
        {'page': 'c'},
        {'page': 'd'},
      ]);
      expect(
        GlazeAppLayout.sanitize({
          'tabs': [
            {'glaze': 'menu'},
          ],
        }),
        isEmpty,
      );
    });

    test('resolve: the theme order, its labels, page tabs past Glaze\'s', () {
      final spec = GlazeAppLayout.fromJson({
        'tabs': [
          {'glaze': 'menu', 'label': 'more'},
          {'page': 'setup', 'label': 'setup', 'icon': 'tools'},
          {'glaze': 'chats'},
          {'page': 'browse'},
        ],
        'strings': {
          'en': {'setup': 'Setup', 'more': 'More'},
        },
      }).widgets;
      final tabs = resolveShellTabs(spec, 'en');
      expect([for (final t in tabs) t.branch], [3, 4, 0, 5]);
      expect(tabs[0].item.label, 'More');
      expect(tabs[1].item.label, 'Setup');
      expect(tabs[1].item.icon, Icons.build_outlined);
      expect(tabs[2].item.labelKey, 'tab_dialogs');
      expect(tabs[3].item.label, 'browse');
      expect(themeTabPage(spec, 4), 'setup');
      expect(themeTabPage(spec, 5), 'browse');
      expect(themeTabPage(spec, 6), isNull);
    });

    test('no theme tabs keeps Glaze\'s four', () {
      final tabs = resolveShellTabs(ThemeWidgetsSpec.empty, 'en');
      expect([for (final t in tabs) t.branch], [0, 1, 2, 3]);
    });

    test('a page tab route maps to its branch', () {
      expect(shellBranchForLocation('/tab/0'), 4);
      expect(shellBranchForLocation('/tab/3'), 7);
      expect(shellBranchForLocation('/tab/4'), isNull);
      expect(shellBranchForLocation('/tab/x'), isNull);
    });
  });

  test('matches filter every list by the field text', () {
    final library = <String, Object>{
      'characters': <Object>[
        <String, Object>{
          'name': 'Alice',
          'creator': '',
          'tags': <Object>['fantasy'],
        },
        <String, Object>{'name': 'Bob', 'creator': '', 'tags': <Object>[]},
      ],
      'chats': <Object>[],
      'presets': <Object>[
        <String, Object>{'name': 'Fantasy RP', 'author': ''},
      ],
      'personas': <Object>[],
    };
    final m = themeWidgetMatches(library, 'FANT');
    expect((m['characters']! as List).length, 1);
    expect((m['presets']! as List).length, 1);
    expect((themeWidgetMatches(library, ' ')['characters']! as List).length, 2);
  });

  testWidgets('a field filters the library; presets and personas select', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preset = ThemePreset(
      id: 't',
      name: 't',
      appLayout: GlazeAppLayout.sanitize({
        'widgets': _source,
        'screens': {
          '/': {'widget': 'Library'},
        },
        'pages': {'setup': 'Setup'},
        'tabs': [
          {'glaze': 'chats'},
          {'page': 'setup'},
        ],
      }),
    );
    final notifier = ThemeNotifier(
      storageFactory: () => Completer<ThemePresetStore>().future,
    );
    // ignore: invalid_use_of_protected_member
    notifier.state = ThemeSettings(activePreset: preset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const ThemeScreen(child: Text('glaze')),
        ),
        GoRoute(
          path: '/tab/0',
          builder: (_, _) => const ThemeScreen(child: SizedBox.shrink()),
        ),
      ],
    );
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => notifier),
          charactersProvider.overrideWith(_Characters.new),
          chatHistoryProvider.overrideWith(_NoChats.new),
          variantGroupStatsProvider.overrideWith(
            (ref) => Stream.value(const {}),
          ),
          characterFoldersProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          folderMembershipsProvider.overrideWith(
            (ref) => Stream.value(FolderMemberships.empty),
          ),
          presetListProvider.overrideWith(_Presets.new),
          personaListProvider.overrideWith(_Personas.new),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp.router(
              theme: AppTheme.dark(preset),
              routerConfig: router,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('character Alice'), findsOneWidget);
    expect(find.text('character Bob'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ali');
    await tester.pumpAndSettle();
    expect(find.text('typed ali'), findsOneWidget);
    expect(find.text('character Alice'), findsOneWidget);
    expect(find.text('character Bob'), findsNothing);

    await tester.tap(find.text('persona Me'));
    await tester.pumpAndSettle();
    expect(container.read(activePersonaIdProvider), 'p1');

    await tester.tap(find.text('preset Plain'));
    await tester.pumpAndSettle();
    expect(container.read(activePresetIdProvider), 'pr1');

    router.go('/tab/0');
    await tester.pumpAndSettle();
    expect(find.text('setup page'), findsOneWidget);
  });

  testWidgets('the tab bar shows the theme\'s tabs and opens their branch', (
    tester,
  ) async {
    final preset = ThemePreset(
      id: 't',
      name: 't',
      appLayout: GlazeAppLayout.sanitize({
        'tabs': [
          {'page': 'setup', 'label': 'setup', 'icon': 'tools'},
          {'glaze': 'menu'},
        ],
        'strings': {
          'en': {'setup': 'Setup'},
        },
      }),
    );
    final notifier = ThemeNotifier(
      storageFactory: () => Completer<ThemePresetStore>().future,
    );
    // ignore: invalid_use_of_protected_member
    notifier.state = ThemeSettings(activePreset: preset);
    final taps = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          theme: AppTheme.dark(preset),
          home: Scaffold(
            bottomNavigationBar: GlassNavBar(currentIndex: 3, onTap: taps.add),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Setup'), findsOneWidget);
    expect(find.text('tab_characters'), findsNothing);
    await tester.tap(find.text('Setup'));
    expect(taps, [4]);
  });
}

class _Characters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [
    Character(id: 'a', name: 'Alice'),
    Character(id: 'b', name: 'Bob'),
  ];
}

class _NoChats extends ChatHistoryNotifier {
  @override
  Future<List<ChatSessionInfo>> build() async => const [];
}

class _Presets extends PresetListNotifier {
  @override
  Future<List<Preset>> build() async => const [
    Preset(id: 'pr1', name: 'Plain'),
  ];
}

class _Personas extends PersonaListNotifier {
  @override
  Future<List<Persona>> build() async => const [Persona(id: 'p1', name: 'Me')];
}
