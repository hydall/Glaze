import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/state/character_folder_provider.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_actions.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_state.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_view.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widgets_spec.dart';
import 'package:go_router/go_router.dart';

const _source = '''
import core.widgets;
import glaze;

widget Home = Column(children: [
  Text(text: ["mode ", data.vars.mode], textDirection: "ltr"),
  IfEqual(
    a: data.vars.open,
    b: true,
    then: Text(text: "open", textDirection: "ltr"),
    otherwise: Text(text: "closed", textDirection: "ltr"),
  ),
  GestureDetector(
    onTap: event "do" { events: [
      { event: "set", args: { key: "mode" } },
      { event: "toggle", args: { key: "open" } },
    ], value: "grid" },
    child: Text(text: "both", textDirection: "ltr"),
  ),
  GestureDetector(
    onTap: event "toggle" { key: "mode", values: ["list", "grid", "cards"] },
    child: Text(text: "cycle", textDirection: "ltr"),
  ),
  GestureDetector(
    onTap: event "set" { key: "mode" },
    child: Text(text: "reset", textDirection: "ltr"),
  ),
  IfEqual(
    a: data.vars.mode,
    b: "cards",
    then: Text(text: "is cards", textDirection: "ltr"),
    otherwise: Text(text: "not cards", textDirection: "ltr"),
  ),
  Fmt(text: "{0} of {1}", args: [2, 9], textDirection: "ltr"),
  CharacterQuery(
    folder: "",
    sort: "name",
    dir: "asc",
    builder: (q) => Column(children: [
      ...for c in q.items: Text(text: ["char ", c.name], textDirection: "ltr"),
    ]),
  ),
]);
''';

void main() {
  test('state keeps scalars only', () {
    final spec = GlazeAppLayout.fromJson({
      'widgets': 'x',
      'state': {
        'a': 'list',
        'b': true,
        'c': 2,
        'd': {'nested': 1},
        'e': 'x' * 201,
        'f': double.infinity,
      },
    }).widgets;
    expect(spec.state, {'a': 'list', 'b': true, 'c': 2});
    expect(ThemeWidgetsSpec.fromJson(spec.toJson()), spec);
  });

  test('a route fills its parameters and query', () {
    expect(
      themeRoute({
        'to': '/chat/:charId',
        'params': {'charId': 'a b'},
        'query': {'tab': 2},
      }),
      '/chat/a%20b?tab=2',
    );
    expect(themeRoute({'to': 'https://example.com'}), isNull);
    expect(themeRoute(<String, Object?>{}), isNull);
  });

  testWidgets('set, toggle and do change the theme state', (tester) async {
    final preset = ThemePreset(
      id: 't',
      name: 't',
      appLayout: GlazeAppLayout.sanitize({
        'widgets': _source,
        'state': {'mode': 'list', 'open': false},
        'screens': {
          '/': {'widget': 'Home'},
        },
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
    expect(find.text('mode list'), findsOneWidget);
    expect(find.text('closed'), findsOneWidget);
    expect(find.text('not cards'), findsOneWidget);
    expect(find.text('2 of 9'), findsOneWidget);
    expect(
      tester.widgetList<Text>(find.textContaining('char ')).map((t) => t.data),
      ['char Alice', 'char Bob'],
    );

    // `do` hands its own `value` to each event it runs.
    await tester.tap(find.text('both'));
    await tester.pumpAndSettle();
    expect(find.text('mode grid'), findsOneWidget);
    expect(find.text('open'), findsOneWidget);

    await tester.tap(find.text('cycle'));
    await tester.pumpAndSettle();
    expect(find.text('mode cards'), findsOneWidget);
    expect(find.text('is cards'), findsOneWidget);

    await tester.tap(find.text('cycle'));
    await tester.pumpAndSettle();
    expect(find.text('mode list'), findsOneWidget);

    container.read(themeWidgetVarsProvider.notifier).setAll({'mode': 'x'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('reset'));
    await tester.pumpAndSettle();
    expect(find.text('mode list'), findsOneWidget);
  });
}

class _Characters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [
    Character(id: 'b', name: 'Bob'),
    Character(id: 'a', name: 'Alice'),
  ];
}

class _NoChats extends ChatHistoryNotifier {
  @override
  Future<List<ChatSessionInfo>> build() async => const [];
}
