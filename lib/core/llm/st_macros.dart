import 'dart:io' show Platform;
import 'dart:math';

import 'macro_limits.dart';

/// What SillyTavern's chat, character, model and time macros read, gathered
/// once per prompt build. Every field is optional so a context built without
/// a chat (a preview, an extension call) still resolves the macros to ''.
class StMacroValues {
  /// The chat log, oldest first, as `(role, text, swipe count, swipe index,
  /// hidden, timestamp ms)`. Roles are Glaze's (`user`, `assistant`,
  /// `system`).
  final List<StChatEntry> chat;

  final String charPrompt;
  final String charInstruction;
  final String charDepthPrompt;
  final String creatorNotes;
  final String firstMessage;
  final List<String> alternateGreetings;
  final String charVersion;
  final String mesExamplesRaw;
  final String systemPrompt;
  final String model;
  final int? maxContext;
  final int? maxResponse;

  /// `normal`, `swipe`, `regenerate`, `continue`, `impersonate`, or '' when
  /// nothing has been generated in this chat yet.
  final String lastGenerationType;

  /// Lorebook entries placed at an outlet, by outlet name.
  final Map<String, String> outlets;

  const StMacroValues({
    this.chat = const [],
    this.charPrompt = '',
    this.charInstruction = '',
    this.charDepthPrompt = '',
    this.creatorNotes = '',
    this.firstMessage = '',
    this.alternateGreetings = const [],
    this.charVersion = '',
    this.mesExamplesRaw = '',
    this.systemPrompt = '',
    this.model = '',
    this.maxContext,
    this.maxResponse,
    this.lastGenerationType = '',
    this.outlets = const {},
  });

  static const empty = StMacroValues();
}

class StChatEntry {
  final String role;
  final String text;
  final int swipeCount;
  final int swipeIndex;
  final bool hidden;
  final int? timestamp;

  const StChatEntry({
    required this.role,
    required this.text,
    this.swipeCount = 0,
    this.swipeIndex = 0,
    this.hidden = false,
    this.timestamp,
  });

  /// ST's `is_system`: a narrator message or one hidden from the prompt.
  bool get isSystem => hidden || role == 'system';
  bool get isUser => role == 'user';
}

/// Resolves one of ST's macros that Glaze's regex passes do not cover;
/// null when [name] is not one of them, so the caller leaves it as text.
/// [args] are already evaluated and trimmed.
String? resolveStMacro(
  String name,
  List<String> args,
  StMacroValues v, {
  required String charName,
  required String userName,
  DateTime? now,
  Random? random,
}) {
  final at = now ?? DateTime.now();
  final arg = args.isEmpty ? null : args.first;
  switch (name.toLowerCase()) {
    case 'space':
      return ' ' * _count(arg, 'space');
    case 'newline':
      return '\n' * _count(arg, 'newline');
    case 'noop' ||
        'comment' ||
        'banned' ||
        'original' ||
        'exampleseparator' ||
        'chatseparator' ||
        'chatstart':
      return '';
    case 'reverse':
      return arg == null
          ? null
          : String.fromCharCodes(arg.runes.toList().reversed);
    case 'input':
      return '';
    case 'maxprompt' || 'maxprompttokens':
      final c = v.maxContext;
      final r = v.maxResponse;
      return c == null || r == null ? '' : '${c - r}';
    case 'maxcontext' || 'maxcontexttokens':
      return v.maxContext?.toString() ?? '';
    case 'maxresponse' || 'maxresponsetokens':
      return v.maxResponse?.toString() ?? '';
    case 'model':
      return v.model;
    case 'outlet':
      return arg == null ? '' : v.outlets[arg] ?? '';
    case 'group' || 'charifnotgroup' || 'groupnotmuted':
      return charName;
    case 'notchar':
      return userName;
    case 'charprompt':
      return v.charPrompt;
    case 'charinstruction':
      return v.charInstruction;
    case 'chardepthprompt':
      return v.charDepthPrompt;
    case 'charcreatornotes' || 'creatornotes':
      return v.creatorNotes;
    case 'charversion' || 'version' || 'char_version':
      return v.charVersion;
    case 'mesexamplesraw':
      return v.mesExamplesRaw;
    case 'charfirstmessage' || 'greeting':
      final i = int.tryParse(arg ?? '0') ?? 0;
      if (i == 0) return v.firstMessage;
      return i > 0 && i <= v.alternateGreetings.length
          ? v.alternateGreetings[i - 1]
          : '';
    case 'systemprompt' ||
        'defaultsystemprompt' ||
        'instructsystem' ||
        'instructsystemprompt':
      return v.systemPrompt;
    case 'ismobile':
      return '${Platform.isAndroid || Platform.isIOS}';
    case 'lastgenerationtype':
      return v.lastGenerationType;
    case 'hasextension':
      return 'false';
    case 'lastmessage':
      return _textAt(v.chat, _lastId(v.chat));
    case 'lastmessageid':
      return _lastId(v.chat)?.toString() ?? '';
    case 'lastusermessage':
      return _textAt(v.chat, _lastId(v.chat, (m) => m.isUser && !m.isSystem));
    case 'lastcharmessage':
      return _textAt(v.chat, _lastId(v.chat, (m) => !m.isUser && !m.isSystem));
    case 'lastswipeid':
      final id = _lastId(v.chat);
      final swipes = id == null ? null : _swipes(v.chat[id]);
      return swipes == null ? '' : '${swipes.count}';
    case 'currentswipeid':
      final id = _lastId(v.chat);
      final swipes = id == null ? null : _swipes(v.chat[id]);
      return swipes == null ? '' : '${swipes.index + 1}';
    case 'firstincludedmessageid':
      // Not tracked: which message the context window starts at is decided
      // after macros run.
      return '';
    case 'firstdisplayedmessageid':
      return v.chat.isEmpty ? '' : '0';
    case 'allchatrange':
      return v.chat.isEmpty ? '' : '0-${v.chat.length - 1}';
    case 'roll':
      return arg == null ? null : _roll(arg, random ?? Random());
    case 'random':
      final list = stMacroList(args);
      if (list.isEmpty) return '';
      return list[(random ?? Random()).nextInt(list.length)];
    case 'time':
      final offset = arg == null
          ? null
          : RegExp(r'^UTC([+-]\d+(?:\.\d+)?)$').firstMatch(arg)?.group(1);
      // ST takes whole hours; Glaze also took fractional ones (`UTC+5.5`).
      final t = offset == null
          ? at
          : at.toUtc().add(
              Duration(minutes: (double.parse(offset) * 60).round()),
            );
      return formatLT(t);
    case 'date':
      return formatLL(at);
    case 'idleduration' || 'idle_duration':
      return _idle(v.chat, at);
    case 'timediff':
      if (args.length < 2) return null;
      final left = DateTime.tryParse(args[0]);
      final right = DateTime.tryParse(args[1]);
      if (left == null || right == null) return 'Invalid date';
      return humanizeDuration(left.difference(right), withSuffix: true);
  }
  if (name.toLowerCase().startsWith('instruct')) return '';
  return null;
}

/// The repeat count of `{{space::N}}` / `{{newline::N}}`, clamped to
/// [MacroLimits.maxRepeat]. A number too long to parse is over the cap too.
int _count(String? arg, String macro) {
  final text = (arg ?? '1').trim();
  final n = int.tryParse(text);
  if (n == null) {
    if (!RegExp(r'^\d+$').hasMatch(text)) return 1;
    reportMacroLimitHit(macro);
    return MacroLimits.maxRepeat;
  }
  if (n < 0) return 0;
  if (n > MacroLimits.maxRepeat) {
    reportMacroLimitHit(macro);
    return MacroLimits.maxRepeat;
  }
  return n;
}

int? _lastId(List<StChatEntry> chat, [bool Function(StChatEntry)? filter]) {
  for (var i = chat.length - 1; i >= 0; i--) {
    if (filter == null || filter(chat[i])) return i;
  }
  return null;
}

String _textAt(List<StChatEntry> chat, int? id) =>
    id == null ? '' : chat[id].text;

/// A message's swipes as ST counts them: a reply always has at least one,
/// a user message none.
({int count, int index})? _swipes(StChatEntry m) {
  if (m.swipeCount > 0) return (count: m.swipeCount, index: m.swipeIndex);
  return m.isUser ? null : (count: 1, index: 0);
}

/// `{{random}}` / `{{pick}}`: the `::` list, or one argument split on
/// commas (`\,` keeps a comma).
List<String> stMacroList(List<String> args) {
  if (args.length != 1) return args;
  const placeholder = '\u0000COMMA\u0000';
  return args.first
      .replaceAll(r'\,', placeholder)
      .split(',')
      .map((s) => s.trim().replaceAll(placeholder, ','))
      .toList();
}

final _dice = RegExp(
  r'^([1-9]\d*)?d([1-9]\d*)([+-]\d+)?$',
  caseSensitive: false,
);

/// `{{roll}}` as ST's droll reads it: `XdY±Z`, a bare number meaning `1dN`;
/// anything else rolls to ''. A roll past [MacroLimits] rolls to '' as well
/// and is reported.
String _roll(String formula, Random random) {
  final f = RegExp(r'^\d+$').hasMatch(formula) ? '1d$formula' : formula;
  final m = _dice.firstMatch(f.replaceAll(' ', ''));
  if (m == null) return '';
  final count = int.tryParse(m.group(1) ?? '1');
  final sides = int.tryParse(m.group(2)!);
  final modifier = int.tryParse(m.group(3) ?? '0');
  if (count == null ||
      sides == null ||
      modifier == null ||
      count > MacroLimits.maxDice ||
      sides > MacroLimits.maxDiceSides ||
      modifier.abs() > MacroLimits.maxDiceModifier) {
    reportMacroLimitHit('roll');
    return '';
  }
  var total = modifier;
  for (var i = 0; i < count; i++) {
    total += random.nextInt(sides) + 1;
  }
  return '$total';
}

/// Time since the user's message before the latest reply, as moment's
/// `humanize()` puts it; `just now` when there is none.
String _idle(List<StChatEntry> chat, DateTime now) {
  var takeNext = false;
  for (var i = chat.length - 1; i >= 0; i--) {
    final m = chat[i];
    if (m.isSystem) continue;
    if (m.isUser && takeNext) {
      final ts = m.timestamp;
      if (ts == null) return 'just now';
      return humanizeDuration(
        now.difference(DateTime.fromMillisecondsSinceEpoch(ts)),
      );
    }
    takeNext = true;
  }
  return 'just now';
}

/// moment.js `duration.humanize()` in English, with its default thresholds.
String humanizeDuration(Duration d, {bool withSuffix = false}) {
  final ms = d.inMilliseconds.abs();
  final seconds = (ms / 1000).round();
  final minutes = (ms / 60000).round();
  final hours = (ms / 3600000).round();
  final days = (ms / 86400000).round();
  final months = (ms / 86400000 / 30.436875).round();
  final years = (ms / 86400000 / 365.2425).round();
  final String text;
  if (seconds < 45) {
    text = 'a few seconds';
  } else if (minutes <= 1) {
    text = 'a minute';
  } else if (minutes < 45) {
    text = '$minutes minutes';
  } else if (hours <= 1) {
    text = 'an hour';
  } else if (hours < 22) {
    text = '$hours hours';
  } else if (days <= 1) {
    text = 'a day';
  } else if (days < 26) {
    text = '$days days';
  } else if (months <= 1) {
    text = 'a month';
  } else if (months < 11) {
    text = '$months months';
  } else if (years <= 1) {
    text = 'a year';
  } else {
    text = '$years years';
  }
  if (!withSuffix) return text;
  return d.isNegative ? '$text ago' : 'in $text';
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// moment's `LT` in English: `3:05 PM`.
String formatLT(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// moment's `LL` in English: `December 12, 2026`.
String formatLL(DateTime t) => '${_months[t.month - 1]} ${t.day}, ${t.year}';

/// ST's `trimScopedContent`: drops the first non-blank line's indentation
/// from every line, then trims.
String trimScopedContent(String content) {
  final lines = content.split('\n');
  final first = lines.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final base = RegExp(r'^[ \t]*').firstMatch(first)!.group(0)!.length;
  if (base == 0) return content.trim();
  return lines
      .map((line) {
        final indent = RegExp(r'^[ \t]*').firstMatch(line)!.group(0)!.length;
        return indent >= base ? line.substring(base) : line.trimLeft();
      })
      .join('\n')
      .trim();
}

/// The names [resolveStMacro] answers, lower-case (`instruct…` too).
const _stMacroNames = {
  'space',
  'newline',
  'noop',
  'comment',
  'banned',
  'original',
  'reverse',
  'input',
  'maxprompt',
  'maxprompttokens',
  'maxcontext',
  'maxcontexttokens',
  'maxresponse',
  'maxresponsetokens',
  'model',
  'outlet',
  'group',
  'charifnotgroup',
  'groupnotmuted',
  'notchar',
  'charprompt',
  'charinstruction',
  'chardepthprompt',
  'charcreatornotes',
  'creatornotes',
  'charversion',
  'version',
  'char_version',
  'mesexamplesraw',
  'charfirstmessage',
  'greeting',
  'systemprompt',
  'defaultsystemprompt',
  'ismobile',
  'lastgenerationtype',
  'hasextension',
  'lastmessage',
  'lastmessageid',
  'lastusermessage',
  'lastcharmessage',
  'lastswipeid',
  'currentswipeid',
  'firstdisplayedmessageid',
  'allchatrange',
  'roll',
  'random',
  'time',
  'date',
  'idleduration',
  'idle_duration',
  'timediff',
  'exampleseparator',
  'chatseparator',
  'chatstart',
  'firstincludedmessageid',
};

bool isStMacro(String name) {
  final lower = name.toLowerCase();
  return _stMacroNames.contains(lower) || lower.startsWith('instruct');
}
