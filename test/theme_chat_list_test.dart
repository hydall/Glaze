import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/state/character_folder_provider.dart';
import 'package:glaze_flutter/core/state/character_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_provider.dart';
import 'package:glaze_flutter/features/chat_history/chat_history_selection_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/glaze_history_widgets.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/glaze_screen_widgets.dart';
import 'package:glaze_flutter/shared/theme/theme_widgets/theme_widget_view.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChatSessionInfo _chat(
  String id,
  String character,
  String group, {
  String text = 'hello',
  String? variant,
}) => ChatSessionInfo(
  sessionId: id,
  characterId: character,
  characterName: character.toUpperCase(),
  variantGroupId: group,
  variantName: variant,
  lastMessage: text,
  lastMessageTime: 0,
  messageCount: 1,
  sessionIndex: 0,
);

const _source = '''
import core.widgets;
import glaze;

widget Chats = Column(children: [
  Fmt(text: "selected {0}", args: [data.chatSelection.count], textDirection: "ltr"),
  Expanded(child: ChatList(
    row: (r) => switch r.entry.single {
      true: GestureDetector(
        onTap: event "selectChat" { id: r.entry.first.sessionId },
        child: Fmt(text: "chat {0}", args: [r.entry.first.characterName], textDirection: "ltr"),
      ),
      default: Disclosure(
        header: (d) => Fmt(
          text: "group {0} {1}",
          args: [r.entry.first.characterName, r.entry.count],
          textDirection: "ltr",
        ),
        child: Column(children: [
          ...for s in r.entry.sessions: Fmt(text: "nested {0}", args: [s.sessionId], textDirection: "ltr"),
        ]),
      ),
    },
    notice: (n) => Text(text: "nothing", textDirection: "ltr"),
  )),
]);
''';

void main() {
  test('chats fold into their variation groups, newest first', () {
    final groups = themeChatGroups(
      [
        _chat('1', 'a', 'g'),
        _chat('2', 'b', 'b', text: 'the storm'),
        _chat('3', 'a2', 'g', variant: 'Pirate'),
      ],
      generating: const {'3'},
      unread: const {'2', '3'},
      selected: const {'2'},
    );
    expect(groups.map((g) => g['id']), ['g', 'b']);
    final g = groups.first;
    expect(g['single'], false);
    expect(g['count'], 2);
    expect(g['variations'], 2);
    expect(g['generating'], true);
    // A reply being written supersedes the unread dot.
    expect(g['unread'], false);
    final third = (g['sessions']! as List)[1] as Map;
    expect(third['variant'], 'Pirate');
    expect(third['fullName'], 'A2 — Pirate');
    final b = groups[1]['first']! as Map;
    expect(b['unread'], true);
    expect(b['selected'], true);

    final flat = themeChatGroups([
      _chat('1', 'a', 'g'),
      _chat('3', 'a2', 'g'),
    ], grouped: false);
    expect(flat.map((g) => g['id']), ['1', '3']);

    final found = themeChatGroups([
      _chat('1', 'a', 'g'),
      _chat('2', 'b', 'b', text: 'The Storm'),
    ], search: 'storm');
    expect(found.map((g) => g['id']), ['b']);
  });

  test('a chat date: the time today, the day this year, else the date', () {
    const locale = DefaultMaterialLocalizations();
    final now = DateTime(2026, 6, 10, 18);
    expect(themeChatDate(locale, DateTime(2026, 6, 10, 9, 5), now), '09:05');
    expect(themeChatDate(locale, DateTime(2026, 2, 3), now), 'Feb 3');
    expect(themeChatDate(locale, DateTime(2024, 2, 3), now), 'Feb 3, 2024');
  });

  test('AppScreen knows Glaze screens by name', () {
    expect(kThemeAppScreens, containsAll(['api', 'presets', 'personas']));
  });

  testWidgets('a theme lists chats, opens groups and selects', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preset = ThemePreset(
      id: 't',
      name: 't',
      appLayout: GlazeAppLayout.sanitize({
        'widgets': _source,
        'screens': {
          '/': {'widget': 'Chats'},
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
          chatHistoryProvider.overrideWith(_Chats.new),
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
    expect(find.text('group A 2'), findsOneWidget);
    expect(find.text('chat B'), findsOneWidget);
    expect(find.text('nested 1'), findsNothing);

    await tester.tap(find.text('group A 2'));
    await tester.pumpAndSettle();
    expect(find.text('nested 1'), findsOneWidget);
    expect(find.text('nested 3'), findsOneWidget);

    await tester.tap(find.text('chat B'));
    await tester.pumpAndSettle();
    expect(container.read(chatHistorySelectionProvider).sessionIds, {'2'});
    expect(find.text('selected 1'), findsOneWidget);
  });
}

class _Characters extends CharactersNotifier {
  @override
  Future<List<Character>> build() async => const [];
}

class _Chats extends ChatHistoryNotifier {
  @override
  Future<List<ChatSessionInfo>> build() async => [
    _chat('1', 'a', 'g'),
    _chat('2', 'b', 'b'),
    _chat('3', 'a', 'g'),
  ];
}
