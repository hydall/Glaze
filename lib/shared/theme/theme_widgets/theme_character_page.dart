import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/db/repositories/character_repo.dart';
import '../../../core/models/character.dart';
import '../../../core/state/character_provider.dart';
import '../../../features/chat/generating_sessions_provider.dart';
import '../../../features/chat/unread_sessions_provider.dart';
import '../../../features/chat/widgets/session_actions.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../utils/time_formatter.dart';
import '../../utils/variant_label.dart';
import '../theme_preset.dart';
import '../theme_provider.dart';
import 'theme_widget_data.dart';
import 'theme_widget_view.dart';

/// How many of a character's chats `data.character.sessions` lists.
const kThemePageSessions = 5;

/// A character's page drawn by the theme's `characterPage` slot, or [child]
/// (Glaze's own page) when the theme has none.
///
/// The widget gets `data.character` ([themeCharacterPageData]); [onEvent]
/// answers the page's own events, [frame] wraps it in the sheet.
class ThemeCharacterPage extends ConsumerWidget {
  const ThemeCharacterPage({
    super.key,
    required this.character,
    required this.onEvent,
    required this.frame,
    required this.child,
  });

  final Character character;
  final bool Function(String name, DynamicMap args) onEvent;
  final Widget Function(Widget themed) frame;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themed = ref.watch(
      themeProvider.select(
        (s) =>
            s.activePreset.appLayoutValue.widgets.slots['characterPage'] !=
            null,
      ),
    );
    if (!themed) return child;
    final id = character.id;
    return ThemeSlot(
      slot: 'characterPage',
      extra: <String, Object>{
        'character': themeCharacterPageData(
          character,
          stats: ref.watch(variantGroupStatsProvider).value ?? const {},
          historyReady: ref.watch(
            chatHistoryProvider.select((s) => s.hasValue),
          ),
          sessions: ref.watch(characterSessionInfosProvider(id)),
          generating: ref.watch(generatingSessionsProvider),
          unread: ref.watch(unreadSessionsProvider),
        ),
      },
      onEvent: onEvent,
      frame: frame,
      child: child,
    );
  }
}

/// [c]'s page as a theme's widget sees it, as `data.character`: what
/// [themeCharacterItem] gives, and
///
/// - `bio` (the creator's notes), `nameLong` (over 40 characters),
///   `variationLabel` (this variation's name when it has others, else
///   empty), `hidden`, `tagCount`;
/// - `historyReady` (the chats have loaded: until then "no chats" would be a
///   guess), `chatCount`, `sessions` (the latest [kThemePageSessions]:
///   `sessionId`, `index`, `title`, `preview`, `time`, `timeAgo`,
///   `messages`, `generating`, `unread`), `moreSessions`;
/// - `prompts` (each filled prompt field: `key`, `label` (a Glaze string
///   key), `text`), `firstMessages` (`number`, `text`, numbered as the
///   editor numbers them), `firstMessageCount`, `hasPrompts`.
DynamicMap themeCharacterPageData(
  Character c, {
  required Map<String, VariantGroupStats> stats,
  required bool historyReady,
  required List<ChatSessionInfo> sessions,
  required Set<String> generating,
  required Set<String> unread,
}) {
  final item = themeCharacterItem(c, stats);
  final name = item['name']! as String;
  final variations = item['variations']! as int;
  final prompts = _prompts(c);
  final greetings = [c.firstMes ?? '', ...c.alternateGreetings];
  final firstMessages = <Object>[
    for (var i = 0; i < greetings.length; i++)
      if (greetings[i].isNotEmpty)
        <String, Object>{'number': i + 1, 'text': greetings[i]},
  ];
  return <String, Object>{
    for (final e in item.entries)
      if (e.value case final Object value) e.key: value,
    'bio': c.creatorNotes?.trim() ?? '',
    'nameLong': name.trim().characters.length > 40,
    'variationLabel': variations > 1 ? variantLabel(c) : '',
    'hidden': c.hidden,
    'tagCount': c.tags.length,
    'historyReady': historyReady,
    'chatCount': sessions.length,
    'sessions': <Object>[
      for (final s in sessions.take(kThemePageSessions))
        <String, Object>{
          'sessionId': s.sessionId,
          'index': s.sessionIndex,
          'title': chatSessionTitle(s),
          'preview': s.lastMessage.length > 200
              ? s.lastMessage.substring(0, 200)
              : s.lastMessage,
          'time': s.lastMessageTime,
          'timeAgo': s.lastMessageTime == 0
              ? ''
              : formatSessionTimeAgo(s.lastMessageTime),
          'messages': s.messageCount,
          'generating': generating.contains(s.sessionId),
          // A reply being written supersedes the unread dot.
          'unread':
              unread.contains(s.sessionId) && !generating.contains(s.sessionId),
        },
    ],
    'moreSessions': sessions.length > kThemePageSessions,
    'prompts': prompts,
    'firstMessages': firstMessages,
    'firstMessageCount': firstMessages.length,
    'hasPrompts': prompts.isNotEmpty || firstMessages.isNotEmpty,
  };
}

List<Object> _prompts(Character c) => <Object>[
  for (final (key, label, text) in [
    ('description', 'label_description', c.description),
    ('personality', 'label_personality', c.personality),
    ('scenario', 'label_scenario', c.scenario),
    ('appearance', 'label_appearance', c.appearance),
    ('mesExample', 'label_mes_example', c.mesExample),
    ('systemPrompt', 'role_system', c.systemPrompt),
    ('postHistory', 'role_system', c.postHistoryInstructions),
  ])
    if (text != null && text.isNotEmpty)
      <String, Object>{'key': key, 'label': label, 'text': text},
];
