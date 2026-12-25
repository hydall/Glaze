import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/state/character_folder_provider.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/glaze_widget_catalog.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_runtime.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_view.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widgets_spec.dart';
import 'package:go_router/go_router.dart';

/// A theme of nobody's: Glaze knows nothing about it but its file.
const _source = '''
import core.widgets;
import glaze;

widget Home = Column(
  children: [
    Text(text: data.strings.hello, textDirection: "ltr"),
    GestureDetector(
      onTap: event "go" { to: "/t/extra" },
      child: Text(text: "open", textDirection: "ltr"),
    ),
    Expanded(child: Original()),
  ],
);

widget Extra = Text(text: ["page ", data.route.params.page], textDirection: "ltr");

widget Tabs = Row(
  children: [
    ...for tab in data.tabs:
      GestureDetector(
        onTap: event "selectTab" { index: tab.index },
        child: Text(text: tab.label, textDirection: "ltr"),
      ),
  ],
);
''';

Map<String, dynamic> _layout() => GlazeAppLayout.sanitize({
  'widgets': _source,
  'screens': {
    '/': {'widget': 'Home'},
  },
  'pages': {'extra': 'Extra'},
  'slots': {'navBar': 'Tabs'},
  'strings': {
    'en': {'hello': 'Hello from the theme'},
  },
});

void main() {
  group('ThemeWidgetsSpec.sanitize', () {
    test('keeps the source, pages, known slots and strings', () {
      final clean = GlazeAppLayout.sanitize({
        'widgets': _source,
        'pages': {'extra': 'Extra', 'bad name': 'X', 'x': 'no spaces'},
        'slots': {'navBar': 'Tabs', 'statusBar': 'Nope'},
        'strings': {
          'en': {'hello': 'Hi', 'n': 3},
          'not a lang': {'a': 'b'},
        },
      });
      expect(clean['widgets'], _source);
      expect(clean['pages'], {'extra': 'Extra'});
      expect(clean['slots'], {'navBar': 'Tabs'});
      expect(clean['strings'], {
        'en': {'hello': 'Hi'},
      });
    });

    test('takes the source as a list of lines', () {
      final clean = GlazeAppLayout.sanitize({
        'widgets': ['import core.widgets;', 'widget A = Text(text: "a");'],
      });
      expect(
        clean['widgets'],
        'import core.widgets;\nwidget A = Text(text: "a");',
      );
    });

    test('drops widget source that names a URL', () {
      for (final bad in [
        'widget A = Image(source: "https://example.com/x.png");',
        'widget A = Text(text: "file:///etc/passwd");',
      ]) {
        expect(GlazeAppLayout.sanitize({'widgets': bad}), isEmpty);
      }
    });

    test('a screen names its widget', () {
      final layout = GlazeAppLayout.fromJson(_layout());
      expect(layout.screens['/']!.widget, 'Home');
      expect(layout.widgets.pages, {'extra': 'Extra'});
      expect(layout.widgets.stringsFor('ru'), {
        'hello': 'Hello from the theme',
      });
    });
  });

  group('ThemeWidgetRuntime', () {
    test('parses the source once and lists its widgets', () {
      final spec = GlazeAppLayout.fromJson(_layout()).widgets;
      final runtime = ThemeWidgetRuntime.of(spec)!;
      expect(runtime.error, isNull);
      expect(runtime.widgetNames, {'Home', 'Extra', 'Tabs'});
      expect(ThemeWidgetRuntime.of(spec), same(runtime));
    });

    test('a source that does not parse draws nothing of its own', () {
      final runtime = ThemeWidgetRuntime.of(
        const ThemeWidgetsSpec(source: 'widget = ;'),
      )!;
      expect(runtime.runtime, isNull);
      expect(runtime.error, isNotNull);
      expect(runtime.has('Home'), isFalse);
    });
  });

  test('the examples in the site docs parse', () {
    // site/docs/themes-app-layout.*.md
    const docs = [
      'import core.widgets;',
      'import glaze;',
      '',
      'widget Chats = GlazeScaffold(',
      '  title: data.strings.title,',
      '  showBack: false,',
      '  body: ListView(children: [',
      '    ...for chat in data.chats:',
      '      ListItem(',
      '        title: chat.characterName,',
      '        subtitle: chat.preview,',
      '        leading: CharacterAvatar(id: chat.characterId, size: 40.0),',
      '        onTap: event "openChat" { characterId: chat.characterId, session: chat.index },',
      '      ),',
      '  ]),',
      ');',
      '',
      'widget Tabs = Row(children: [',
      '  ...for tab in data.tabs:',
      '    Expanded(child: GestureDetector(',
      '      onTap: event "selectTab" { index: tab.index },',
      '      child: Column(mainAxisSize: "min", children: [',
      '        TabIcon(index: tab.index),',
      '        Text(text: tab.label),',
      '      ]),',
      '    )),',
      ']);',
      '',
      'widget Library = Column(children: [',
      '  SearchField(id: "q", hint: "Search"),',
      '  Expanded(child: ListView(children: [',
      '    ...for c in data.matches.q.characters:',
      '      ListItem(',
      '        title: c.name,',
      '        leading: CharacterAvatar(id: c.id, size: 40.0),',
      '        onTap: event "openChat" { characterId: c.id },',
      '      ),',
      '    ...for p in data.personas:',
      '      ListItem(',
      '        title: p.name,',
      '        leading: PersonaAvatar(id: p.id, size: 32.0),',
      '        selected: p.active,',
      '        onTap: event "selectPersona" { id: p.id },',
      '      ),',
      '  ])),',
      ']);',
    ];
    final spec = GlazeAppLayout.fromJson(
      GlazeAppLayout.sanitize({'widgets': docs}),
    ).widgets;
    final runtime = ThemeWidgetRuntime.of(spec)!;
    expect(runtime.error, isNull);
    expect(runtime.widgetNames, {'Chats', 'Tabs', 'Library'});
  });

  test('theme images load only what the theme bundles', () {
    expect(themeImageProvider('https://example.com/a.png'), isNull);
    expect(themeImageProvider('/etc/passwd'), isNull);
    expect(themeImageProvider('file:///x.png'), isNull);
    expect(themeImageProvider('data:text/plain;base64,aGk='), isNull);
    expect(
      themeImageProvider(
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      ),
      isA<MemoryImage>(),
    );
    expect(themeImageProvider('assets/fonts/x.png'), isA<AssetImage>());
  });

  test('theme widgets navigate only inside the app', () {
    expect(appRouteOrNull('/characters'), '/characters');
    expect(appRouteOrNull('/t/setup?x=1'), '/t/setup?x=1');
    expect(appRouteOrNull('//evil.com/x'), isNull);
    expect(appRouteOrNull('https://evil.com'), isNull);
    expect(appRouteOrNull('characters'), isNull);
    expect(appRouteOrNull(3), isNull);
  });

  group('drawing', () {
    late ThemeNotifier notifier;
    late ThemePreset preset;

    setUp(() {
      preset = ThemePreset(id: 't', name: 't', appLayout: _layout());
      notifier = ThemeNotifier(
        storageFactory: () => Completer<ThemePresetStore>().future,
      );
      // ignore: invalid_use_of_protected_member
      notifier.state = ThemeSettings(activePreset: preset);
    });

    Widget app(
      Widget Function(GoRouter router) build,
      GoRouter router,
    ) => ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => notifier),
        charactersProvider.overrideWith(_NoCharacters.new),
        chatHistoryProvider.overrideWith(_NoChats.new),
        variantGroupStatsProvider.overrideWith((ref) => Stream.value(const {})),
        characterFoldersProvider.overrideWith((ref) => Stream.value(const [])),
        folderMembershipsProvider.overrideWith(
          (ref) => Stream.value(FolderMemberships.empty),
        ),
      ],
      child: build(router),
    );

    GoRouter router() => GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const ThemeScreen(child: Text('glaze home')),
        ),
        GoRoute(
          path: '/other',
          builder: (_, _) => const ThemeScreen(child: Text('glaze other')),
        ),
        GoRoute(
          path: kThemePageRoute,
          builder: (_, _) => const ThemeScreen(child: MissingThemePage()),
        ),
      ],
    );

    testWidgets('a theme widget replaces a screen and embeds the original', (
      tester,
    ) async {
      final r = router();
      await tester.pumpWidget(
        app(
          (r) =>
              MaterialApp.router(theme: AppTheme.dark(preset), routerConfig: r),
          r,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hello from the theme'), findsOneWidget);
      expect(find.text('glaze home'), findsOneWidget);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('page extra'), findsOneWidget);

      r.go('/other');
      await tester.pumpAndSettle();
      expect(find.text('glaze other'), findsOneWidget);
    });

    testWidgets('a chrome slot gets its data and answers its events', (
      tester,
    ) async {
      final taps = <int>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => notifier),
            charactersProvider.overrideWith(_NoCharacters.new),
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
          ],
          child: MaterialApp(
            theme: AppTheme.dark(preset),
            home: ThemeSlot(
              slot: 'navBar',
              extra: const <String, Object>{
                'tabs': <Object>[
                  <String, Object>{'index': 0, 'label': 'One'},
                  <String, Object>{'index': 1, 'label': 'Two'},
                ],
              },
              onEvent: (name, args) {
                if (name != 'selectTab') return false;
                taps.add(args['index']! as int);
                return true;
              },
              child: const Text('glaze tabs'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('glaze tabs'), findsNothing);
      await tester.tap(find.text('Two'));
      expect(taps, [1]);
    });

    testWidgets('without theme widgets Glaze draws its own', (tester) async {
      // ignore: invalid_use_of_protected_member
      notifier.state = const ThemeSettings(
        activePreset: ThemePreset(id: 'p', name: 'p'),
      );
      final r = router();
      await tester.pumpWidget(
        app((r) => MaterialApp.router(routerConfig: r), r),
      );
      await tester.pumpAndSettle();
      expect(find.text('glaze home'), findsOneWidget);
      expect(find.text('Hello from the theme'), findsNothing);
    });
  });
}

class _NoCharacters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [];
}

class _NoChats extends ChatHistoryNotifier {
  @override
  Future<List<ChatSessionInfo>> build() async => const [];
}
