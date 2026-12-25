import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_provider.dart' show avatarVersionProvider;
import '../../../features/chat/generating_sessions_provider.dart';
import '../../../features/chat/unread_sessions_provider.dart';
import '../../../features/chat/widgets/session_actions.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../../features/chat_history/chat_history_selection_provider.dart';
import '../../../features/chat_history/widgets/message_preview_text.dart';
import '../../../features/chat_history/widgets/typing_dots.dart';
import '../../../features/settings/app_settings_provider.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/variation_chip.dart';

/// The `glaze` widgets for the chat list (glaze_widget_catalog.dart lists
/// them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `ChatList` | `search`, `padding`, `row` (builder), `notice` (builder) : the chats, newest first, built lazily as they scroll in |
/// | `ChatCover` | `sessionId`, `group` (the group's own art rather than this variation's) : the character's art filling its box, or a panel with their initial |
/// | `TypingDots` | `color`, `size` : three dots that pulse in turn |
/// | `MessagePreview` | `text`, `style`, `maxLines` : a message with its inline markdown applied |
/// | `DateText` | `time` (ms), `style` : the time for today, the month and day for this year, else the date; the full date as a tooltip |
/// | `VariationChip` | `name`, `maxWidth` : a variation's name as a small pill |
/// | `Disclosure` | `header` (builder), `child`, `open` (at first), `onLongPress` : a tap on the header shows `child` under it, or hides it; the header's builder gets `open` |
/// | `BackGuard` | `active`, `onBack`, `child` : while `active` (true, or text that is not blank: a search field's), the system back fires `onBack` instead of leaving |
///
/// `ChatList` hands `row` one `entry` at a time: a character's chats when
/// the user groups them by character (settings), else one chat. An entry has
/// `id`, `single` (one chat), `count`, `variations` (how many of the
/// character's variations it holds), `generating`, `unread`, `first` (its
/// newest chat) and `sessions`. A chat has `sessionId`, `characterId`,
/// `characterName`, `fullName` (with the variation), `variant`, `title`
/// (its name, or "Chat N"), `preview` (the last message), `time` (ms),
/// `messages`, `index`, `generating`, `unread`, `selected`. `notice` is
/// drawn instead while there is nothing to list; it gets `loading`,
/// `error` and `searching`.
final Map<String, LocalWidgetBuilder> glazeHistoryWidgets = {
  'ChatList': (context, source) {
    final search = (source.v<String>(['search']) ?? '').trim().toLowerCase();
    final padding = ArgumentDecoders.edgeInsets(source, ['padding']);
    source.isMap(['row']);
    source.isMap(['notice']);
    return Consumer(
      builder: (context, ref, _) {
        final grouped = ref.watch(
          appSettingsProvider.select((s) => s.value?.groupDialogs ?? true),
        );
        final generating = ref.watch(generatingSessionsProvider);
        final unread = ref.watch(unreadSessionsProvider);
        final selection = ref.watch(chatHistorySelectionProvider);
        final async = ref.watch(chatHistoryProvider);
        Widget notice({bool loading = false, bool error = false}) => Padding(
          padding: padding ?? EdgeInsets.zero,
          child: source.builder(
            ['notice'],
            <String, Object>{
              'loading': loading,
              'error': error,
              'searching': search.isNotEmpty,
            },
          ),
        );
        if (async.isLoading && !async.hasValue) return notice(loading: true);
        if (async.hasError && !async.hasValue) return notice(error: true);
        final groups = themeChatGroups(
          async.value ?? const [],
          search: search,
          grouped: grouped,
          generating: generating,
          unread: unread,
          selected: selection.sessionIds,
        );
        if (groups.isEmpty) return notice();
        return ListView.builder(
          padding: padding,
          itemCount: groups.length,
          itemBuilder: (context, i) => KeyedSubtree(
            key: ValueKey(groups[i]['id']),
            child: source.builder(
              ['row'],
              <String, Object>{'entry': groups[i]},
            ),
          ),
        );
      },
    );
  },
  'ChatCover': (context, source) => _ChatCover(
    sessionId: source.v<String>(['sessionId']) ?? '',
    group: source.v<bool>(['group']) ?? false,
  ),
  'TypingDots': (context, source) => TypingDots(
    color:
        ArgumentDecoders.color(source, ['color']) ??
        Theme.of(context).colorScheme.primary,
    size: source.v<double>(['size']) ?? 6,
  ),
  'MessagePreview': (context, source) => MessagePreviewText(
    raw: source.v<String>(['text']) ?? '',
    style:
        ArgumentDecoders.textStyle(source, ['style']) ??
        DefaultTextStyle.of(context).style,
    maxLines: (source.v<int>(['maxLines']) ?? 1).clamp(1, 10),
  ),
  'DateText': (context, source) {
    final time = source.v<int>(['time']) ?? 0;
    if (time <= 0) return const SizedBox.shrink();
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    final locale = MaterialLocalizations.of(context);
    return Tooltip(
      message: locale.formatFullDate(date),
      child: Text(
        themeChatDate(locale, date, DateTime.now()),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ArgumentDecoders.textStyle(source, ['style']),
      ),
    );
  },
  'VariationChip': (context, source) => VariationChip(
    name: source.v<String>(['name']) ?? '',
    maxWidth: source.v<double>(['maxWidth']) ?? 110,
  ),
  'Disclosure': (context, source) {
    source.isMap(['header']);
    return _Disclosure(
      initiallyOpen: source.v<bool>(['open']) ?? false,
      onLongPress: source.voidHandler(['onLongPress']),
      header: (open) =>
          source.builder(['header'], <String, Object>{'open': open}),
      child: source.optionalChild(['child']),
    );
  },
  'BackGuard': (context, source) {
    final active =
        source.v<bool>(['active']) ??
        (source.v<String>(['active'])?.trim().isNotEmpty ?? false);
    final onBack = source.voidHandler(['onBack']);
    return PopScope(
      canPop: !active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack?.call();
      },
      child: source.child(['child']),
    );
  },
};

/// [sessions] as `ChatList` lists them: filtered by [search] (names, the
/// session's name and its last message), one entry per character's
/// variation group when [grouped], else per chat. Kept in the order given
/// (newest first), both entries and the chats inside them.
List<DynamicMap> themeChatGroups(
  List<ChatSessionInfo> sessions, {
  String search = '',
  bool grouped = true,
  Set<String> generating = const {},
  Set<String> unread = const {},
  Set<String> selected = const {},
}) {
  bool matches(ChatSessionInfo s) =>
      search.isEmpty ||
      s.characterName.toLowerCase().contains(search) ||
      (s.variantName?.toLowerCase().contains(search) ?? false) ||
      (s.sessionName?.toLowerCase().contains(search) ?? false) ||
      s.lastMessage.toLowerCase().contains(search);
  final groups = <String, List<ChatSessionInfo>>{};
  for (final s in sessions) {
    if (!matches(s)) continue;
    groups
        .putIfAbsent(grouped ? s.variantGroupId : s.sessionId, () => [])
        .add(s);
  }
  DynamicMap item(ChatSessionInfo s) {
    final isGenerating = generating.contains(s.sessionId);
    return <String, Object>{
      'sessionId': s.sessionId,
      'characterId': s.characterId,
      'characterName': s.characterName,
      'fullName': s.fullCharacterName,
      'variant': s.variantName?.trim() ?? '',
      'title': chatSessionTitle(s),
      'preview': s.lastMessage.length > 300
          ? s.lastMessage.substring(0, 300)
          : s.lastMessage,
      'time': s.lastMessageTime,
      'messages': s.messageCount,
      'index': s.sessionIndex,
      'generating': isGenerating,
      'unread': !isGenerating && unread.contains(s.sessionId),
      'selected': selected.contains(s.sessionId),
    };
  }

  return [
    for (final e in groups.entries)
      () {
        final items = [for (final s in e.value) item(s)];
        final anyGenerating = items.any((i) => i['generating'] == true);
        return <String, Object>{
          'id': e.key,
          'single': items.length == 1,
          'count': items.length,
          'variations': e.value.map((s) => s.characterId).toSet().length,
          'generating': anyGenerating,
          'unread': !anyGenerating && items.any((i) => i['unread'] == true),
          'first': items.first,
          'sessions': items,
        };
      }(),
  ];
}

/// A chat's date in a list: the time today, the month and day this year,
/// else the short date.
String themeChatDate(
  MaterialLocalizations locale,
  DateTime date,
  DateTime now,
) {
  if (DateUtils.isSameDay(date, now)) {
    return locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: true,
    );
  }
  return date.year == now.year
      ? locale.formatShortMonthDay(date)
      : locale.formatShortDate(date);
}

class _ChatCover extends ConsumerWidget {
  const _ChatCover({required this.sessionId, required this.group});

  final String sessionId;

  /// The group's original rather than this chat's variation, so a group's
  /// face does not change with the variation chatted with last.
  final bool group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(avatarVersionProvider);
    final info = ref.watch(
      chatHistoryProvider.select(
        (async) =>
            async.value?.where((s) => s.sessionId == sessionId).firstOrNull,
      ),
    );
    final cs = Theme.of(context).colorScheme;
    final path = info == null
        ? null
        : group
        ? info.groupAvatarPath ?? info.avatarPath
        : info.avatarPath;
    final initial = (info?.characterName ?? '').trim().characters;
    final fallback = LayoutBuilder(
      builder: (context, box) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: FittedBox(
            child: Text(
              initial.isEmpty ? '?' : initial.first.toUpperCase(),
              style: TextStyle(
                fontSize: box.maxWidth.isFinite ? box.maxWidth * .52 : 20,
                fontWeight: FontWeight.w500,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
    final image = glazeAvatarImage(path);
    return SizedBox.expand(
      child: image == null
          ? fallback
          : Image(
              image: image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _Disclosure extends StatefulWidget {
  const _Disclosure({
    required this.initiallyOpen,
    required this.header,
    required this.child,
    this.onLongPress,
  });

  final bool initiallyOpen;
  final Widget Function(bool open) header;
  final Widget? child;
  final VoidCallback? onLongPress;

  @override
  State<_Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<_Disclosure> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          type: MaterialType.transparency,
          textStyle: DefaultTextStyle.of(context).style,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onLongPress,
            child: Semantics(expanded: _open, child: widget.header(_open)),
          ),
        ),
        if (_open && child != null) child,
      ],
    );
  }
}
