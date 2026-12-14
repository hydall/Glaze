/// Pure-Dart port of the SillyTavern `janitor-lorebook` plugin's `separate.cjs`.
///
/// Isolates the injected **closed-lorebook** text from a captured JanitorAI
/// `generateAlpha` payload. Activated entries land in the latest user turn
/// (a leading `<context>` block, see [userTurnLore]) and, on older
/// deployments, in the system message. JanitorAI assembles
/// `messages[0].content` (role: system) as:
///
/// ```
/// [ jailbreak / system prefix ]            <- leading bracketed block(s)
/// <{{char}}'s Persona> ... </...Persona>   <- character card
/// <UserPersona> ... </UserPersona>         <- user persona
/// <Scenario> ... </Scenario>               <- scenario (optional)
/// <Example...> ... </Example...>           <- example dialogue (optional)
/// <triggered lorebook entries ...>         <- everything else (what we want)
/// ```
///
/// No Flutter / IO dependencies — this is the deterministic, unit-tested core
/// of the extractor.
library;

/// A wrapper block removed from the system content, kept for diagnostics.
class RemovedBlock {
  final String label;
  final String text;
  const RemovedBlock(this.label, this.text);
}

/// Result of [separate]: the isolated [lorebookText], the [removed] wrapper
/// blocks, and a blank-line split of the lorebook text into [entries].
class SeparationResult {
  final String systemContent;
  final String lorebookText;
  final List<RemovedBlock> removed;
  final List<String> entries;
  const SeparationResult({
    required this.systemContent,
    required this.lorebookText,
    required this.removed,
    required this.entries,
  });
}

String _norm(String s) =>
    s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// Reads the role:`system` message content from a captured `generateAlpha`
/// payload. Returns '' when absent.
String getSystemContent(Map<String, dynamic> payload) {
  final msgs = payload['messages'];
  if (msgs is! List) return '';
  for (final m in msgs) {
    if (m is Map && m['role'] == 'system' && m['content'] is String) {
      return m['content'] as String;
    }
  }
  return '';
}

/// The content of the last role:`user` message in [payload], or '' when it
/// has none.
String _lastUserContent(Map<String, dynamic> payload) {
  final msgs = payload['messages'];
  if (msgs is! List) return '';
  for (final m in msgs.reversed) {
    if (m is Map && m['role'] == 'user') {
      final c = m['content'];
      return c is String ? c : '';
    }
  }
  return '';
}

final _leadingContext = RegExp(
  r'^\s*<context>\s*([\s\S]*?)\s*</context>',
  caseSensitive: false,
);

/// The lore JanitorAI injected at the start of the latest user turn, inside a
/// leading `<context>…</context>` wrapper. JanitorAI now puts activated
/// lorebook entries there, ahead of the message itself, instead of (or as well
/// as) the system message. Only the leading wrapper is read, never a
/// `<context>` typed inside the message. Port of JAR `getUserContext`.
String getUserContext(Map<String, dynamic> payload) {
  final m = _leadingContext.firstMatch(_lastUserContent(payload));
  return m != null ? m[1]!.trim() : '';
}

/// A chat-history line for the neutral `"."` probe (`Name: .` or a bare `.`). The trigger
/// send follows the unanswered probe, so JanitorAI folds the probe into the
/// same user turn as history, right before the trigger text.
final _neutralHistoryLine =
    RegExp(r'(?:^|\n)(?:[^\n]{1,100}:)?[ \t]*\.[ \t]*$');

/// JanitorAI's banned-words instruction, appended after the user's message
/// when the account has `bad_words` set. Account configuration, not lore.
final _badWordsNote = RegExp(
  r'^SYSTEM NOTE: Do not include the following words/phrases in your output '
  r'under any circumstances: "[^"\n]*"(?:, "[^"\n]*")*$',
);

/// Everything JanitorAI added around [submitted] in the latest user turn of
/// [payload]: the lore injected before it (with the probe's history line
/// dropped) and anything appended after it (minus the banned-words note).
/// Returns null when [submitted] is not found exactly once — then the caller
/// falls back to [getUserContext]. Port of JAR `getUserAdditions`.
String? getUserAdditions(Map<String, dynamic> payload, String submitted) {
  final needle = submitted.trim();
  if (needle.isEmpty) return null;
  final content = _lastUserContent(payload);
  final pos = content.indexOf(needle);
  if (pos < 0 || pos != content.lastIndexOf(needle)) return null;
  var before = content.substring(0, pos).trimRight();
  before = before.replaceFirst(_neutralHistoryLine, '');
  final after = content.substring(pos + needle.length).trim();
  final parts = [
    before.trim(),
    if (!_badWordsNote.hasMatch(after)) after,
  ].where((s) => s.isNotEmpty);
  return parts.join('\n\n');
}

/// The lorebook text JanitorAI injected into the latest user turn of
/// [payload], unwrapped from its `<context>` tag. [submitted] is the text the
/// capture sent; when it can be located, everything around it is taken (lore
/// injected without the tag included), otherwise the leading `<context>` block.
String userTurnLore(Map<String, dynamic> payload, {String submitted = ''}) {
  final additions = getUserAdditions(payload, submitted);
  if (additions == null) return getUserContext(payload);
  return additions
      .replaceFirstMapped(_leadingContext, (m) => m[1]!)
      .trim();
}

// Regexes ported verbatim from separate.cjs. Dart uses [\s\S] for "any char
// including newline" (no /s flag needed) and supports inline-grouped flags via
// RegExp(caseSensitive/multiLine).
final _leadingJailbreak = RegExp(r'^\s*(?:\[[^\]]*\]\s*)+');
final _personaBlock =
    RegExp(r'<[^<>\n]*?Persona>[\s\S]*?</[^<>\n]*?Persona>', caseSensitive: false);
final _scenarioBlock =
    RegExp(r'<Scenario>[\s\S]*?</Scenario>', caseSensitive: false);
final _exampleBlock = RegExp(
    r'<Example[^<>\n]*>[\s\S]*?</Example[^<>\n]*>',
    caseSensitive: false);

/// Removes leading bracketed jailbreak/system prefix and the
/// `<...Persona>` / `<Scenario>` / `<Example>` blocks. Returns the stripped
/// text plus the removed blocks (labelled). Public for the lore budget
/// ([janitor_lore_budget.dart]), which measures both sides of the split.
({String out, List<RemovedBlock> removed}) stripWrappers(String text) {
  final removed = <RemovedBlock>[];
  var out = text;

  out = out.replaceFirstMapped(_leadingJailbreak, (m) {
    final t = m[0]!.trim();
    if (t.isNotEmpty) removed.add(RemovedBlock('jailbreak', t));
    return '';
  });

  out = out.replaceAllMapped(_personaBlock, (m) {
    final block = m[0]!;
    final label = RegExp(r'^<\s*userpersona', caseSensitive: false).hasMatch(block)
        ? 'userPersona'
        : 'card';
    removed.add(RemovedBlock(label, block));
    return '\n';
  });

  out = out.replaceAllMapped(_scenarioBlock, (m) {
    removed.add(RemovedBlock('scenario', m[0]!));
    return '\n';
  });

  out = out.replaceAllMapped(_exampleBlock, (m) {
    removed.add(RemovedBlock('example', m[0]!));
    return '\n';
  });

  return (out: out, removed: removed);
}

/// Drops lines from [text] that also appear (normalised) in [knownCard], to
/// scrub any card text that survived wrapper stripping. Only lines >= 12 chars
/// are considered (avoids dropping short shared phrases).
({String out, List<String> removed}) _subtractKnownCard(
    String text, String knownCard) {
  if (knownCard.trim().isEmpty) return (out: text, removed: const []);
  final known = <String>{};
  for (final line in knownCard.split('\n')) {
    final n = _norm(line);
    if (n.length >= 12) known.add(n);
  }
  final removed = <String>[];
  final kept = <String>[];
  for (final line in text.split('\n')) {
    final n = _norm(line);
    if (n.length >= 12 && known.contains(n)) {
      removed.add(line);
    } else {
      kept.add(line);
    }
  }
  return (out: kept.join('\n'), removed: removed);
}

/// Builds a whitespace/punctuation-tolerant regex source from a verbatim string.
/// Public because the field diff ([janitor_field_diff.dart]) matches the same
/// server-rewritten text and must tolerate the same drift.
///
/// The public-entry content is injected into `generateAlpha` verbatim, but the
/// server (and our own tidying) can change *whitespace* (collapse runs, swap
/// newlines for spaces, trim) and *glyphs* (straight vs. curly quotes/
/// apostrophes, hyphen vs. en/em dash). We match literally except that any
/// whitespace run matches any other, and quote/apostrophe/dash variants match
/// each other. Everything else (including regex metacharacters) is escaped.
/// Port of separate.cjs `loosePattern`.
String loosePattern(String needle) => needle
    .replaceAllMapped(RegExp(r'[.*+?^${}()|[\]\\]'), (m) => '\\${m[0]}')
    .replaceAll(RegExp(r'\s+'), r'\s+')
    .replaceAll(RegExp(r'''['‘’ʼ]'''), r"['‘’ʼ]")
    .replaceAll(RegExp(r'["“”]'), r'["“”]')
    .replaceAll(RegExp(r'[-–—]'), r'[-–—]');

/// Removes PUBLIC-lorebook entry text from the isolated lorebook text.
///
/// A character's public and closed lorebooks are injected into the SAME
/// `generateAlpha` system message, so the extracted text contains both. The
/// public entries' `content` is injected **verbatim**, so we cut it back out
/// (with the whitespace/glyph tolerance of [loosePattern]) — entries that
/// never triggered simply aren't found and are skipped. Port of separate.cjs
/// `stripPublicEntries`.
({String out, List<String> removed}) _stripPublicEntries(
    String text, List<String> publicContents) {
  if (publicContents.isEmpty) return (out: text, removed: const []);
  var out = text;
  final removed = <String>[];
  for (final content in publicContents) {
    final needle = content.trim();
    if (needle.length < 12) continue;
    RegExp re;
    try {
      re = RegExp(loosePattern(needle), caseSensitive: false);
    } catch (_) {
      continue;
    }
    out = out.replaceAllMapped(re, (m) {
      removed.add(m[0]!);
      return '\n';
    });
  }
  return (out: out, removed: removed);
}

String _tidy(String text) => text
    .replaceAll(RegExp(r'[ \t]+\n'), '\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// [text] with the verbatim content of the character's PUBLIC lorebook entries
/// removed and the gaps tidied — what [separate] does inline, available on its
/// own for text that was isolated before those entries were known (a public
/// script the user converts after the capture) and for the field diff, which
/// subtracts them from every block it recovers.
String withoutPublicEntries(String text, List<String> publicContents) =>
    publicContents.isEmpty
        ? text
        : _tidy(_stripPublicEntries(text, publicContents).out);

/// Splits the isolated lorebook text into discrete entry blocks on blank lines.
List<String> splitEntries(String text) => text
    .split(RegExp(r'\n\s*\n'))
    .map((b) => b.trim())
    .where((b) => b.isNotEmpty)
    .toList();

/// Joins the lorebook text isolated from several captures into one, each entry
/// block once, in the order it was first seen. Passes of a split trigger fire
/// overlapping sets of entries, and the server assembles an entry identically
/// whichever pass fired it, so a block-level match is enough.
String mergeLorebookTexts(Iterable<String> texts) {
  final seen = <String>{};
  final blocks = <String>[];
  for (final text in texts) {
    for (final block in splitEntries(text)) {
      if (seen.add(_norm(block))) blocks.add(block);
    }
  }
  return blocks.join('\n\n');
}

/// Pulls the character-card text (inner of `<{{char}}'s Persona>`, NOT the user
/// persona). Returns '' when absent.
String extractCard(Map<String, dynamic> payload) {
  final sys = getSystemContent(payload);
  final re = RegExp(
      r'<([^<>\n]*?)Persona>([\s\S]*?)</[^<>\n]*?Persona>',
      caseSensitive: false);
  for (final m in re.allMatches(sys)) {
    if (RegExp(r'^\s*user', caseSensitive: false).hasMatch(m[1]!)) continue;
    return m[2]!.trim();
  }
  return '';
}

/// Pulls the character name from the persona tag (`<Name's Persona>`).
String extractCharName(Map<String, dynamic> payload) {
  final sys = getSystemContent(payload);
  final m = RegExp(r'<([^<>\n]*?)Persona>', caseSensitive: false).firstMatch(sys);
  if (m != null) {
    final name = m[1]!.replaceAll(RegExp(r"['’]s\s*$", caseSensitive: false), '').trim();
    if (name.toLowerCase() != 'user') return name;
  }
  return '';
}

String extractScenario(Map<String, dynamic> payload) {
  final m = RegExp(r'<Scenario>([\s\S]*?)</Scenario>', caseSensitive: false)
      .firstMatch(getSystemContent(payload));
  return m != null ? m[1]!.trim() : '';
}

String extractExample(Map<String, dynamic> payload) {
  final m = RegExp(r'<Example[^<>\n]*?>([\s\S]*?)</Example[^<>\n]*?>',
          caseSensitive: false)
      .firstMatch(getSystemContent(payload));
  return m != null ? m[1]!.trim() : '';
}

/// The first assistant message in the payload (JanitorAI's first greeting).
String extractFirstMessage(Map<String, dynamic> payload) {
  final msgs = payload['messages'];
  if (msgs is! List) return '';
  for (final m in msgs) {
    if (m is Map && m['role'] == 'assistant' && m['content'] is String) {
      return (m['content'] as String).trim();
    }
  }
  return '';
}

/// Shortest name that may be swapped back to a macro. A one- or two-letter
/// name matches everywhere and would shred the text.
const int _minMacroNeedle = 3;

/// Puts the `{{char}}` / `{{user}}` macros back into captured text.
///
/// JanitorAI expands macros **before** it assembles the prompt, so everything we
/// capture carries real names where the card's macros used to be. `{{user}}` is
/// normally handled upstream (the capture binds a persona literally named
/// `{{user}}`, making the substitution a no-op) — [userName] is only for the
/// fallback path where that persona could not be created, and is the name that
/// got baked in instead. [charNames] are the character's names as JanitorAI
/// knows them (`name`, `chat_name`, the persona-tag name); each is swapped back
/// to `{{char}}`. Names shorter than [_minMacroNeedle] are left alone.
String restoreMacros(
  String text, {
  List<String> charNames = const [],
  String? userName,
}) {
  if (text.isEmpty) return text;
  var out = text;
  // Longest first: swapping "Anna" before "Anna Lee" would leave "{{char}} Lee".
  final chars = charNames
      .map((n) => n.trim())
      .where((n) => n.length >= _minMacroNeedle)
      .toSet()
      .toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final name in chars) {
    out = out.replaceAll(name, '{{char}}');
  }
  final user = userName?.trim() ?? '';
  if (user.length >= _minMacroNeedle) out = out.replaceAll(user, '{{user}}');
  return out;
}

/// JanitorAI's credit line, `created by {author} 2026© on janitorai.com`. The
/// author, year and copyright sign are all taken by the lazy middle, so a
/// missing year, `(c)` instead of `©` or another year still match; the domain
/// tolerates `janitor.ai`, `janitorai.com` and `janitor.ai.com`.
/// Never crosses a line break, so it cannot swallow the text around it.
const String _creditCore = r'created[ \t]+by[ \t]+[^\n]{1,120}?[ \t]+on[ \t]+'
    r'(?:https?://)?(?:www\.)?janitor\.?ai(?:\.com)?\b/?';
const String _creditDecor = r'[\[\]()*_~|>\-–—.! \t]*';

/// The credit alone on its line (plus markdown/bracket decoration), removed
/// together with its line break.
final RegExp _creditLine = RegExp(
  '^$_creditDecor$_creditCore$_creditDecor(?:\\r?\\n|\$)',
  caseSensitive: false,
  multiLine: true,
);

/// The credit appended to or embedded in a line of real text.
final RegExp _creditInline = RegExp(
  '[ \\t]*[\\[(*_~]*[ \\t]*$_creditCore[\\])*_~]*[.!]?',
  caseSensitive: false,
);

/// Removes JanitorAI's `created by {author} 2026© on janitorai.com` credit,
/// which JanitorAI stamps into the assembled prompt, from captured text. Text
/// without a credit comes back untouched.
String stripJanitorCredit(String text) {
  if (text.isEmpty || !_creditInline.hasMatch(text)) return text;
  return _tidy(text.replaceAll(_creditLine, '').replaceAll(_creditInline, ''));
}

/// Isolates the closed-lorebook text from [payload]. Pass the known card text
/// (e.g. [extractCard]) as [knownCard] to scrub any card lines that leaked past
/// wrapper stripping, and the verbatim entry contents of the character's PUBLIC
/// lorebooks as [publicContents] so they are always subtracted and never leak
/// into the closed book (both lorebooks are injected into the same prompt).
///
/// Lore is read from two places: the system message, outside the card's
/// wrapper blocks, and the latest user turn ([userTurnLore]), where JanitorAI
/// now injects activated entries. [submitted] is the text the capture sent in
/// that turn, so it can be told apart from what JanitorAI added. Port of
/// separate.cjs `separate(payload, knownCard, publicContents)` plus JAR's
/// user-turn context recovery.
SeparationResult separate(
  Map<String, dynamic> payload, [
  String knownCard = '',
  List<String> publicContents = const [],
  String submitted = '',
]) {
  final systemContent = getSystemContent(payload);
  final a = stripWrappers(systemContent);
  final b = _subtractKnownCard(a.out, knownCard);
  final c = _stripPublicEntries(b.out, publicContents);
  final systemLore = _tidy(c.out);

  final userB =
      _subtractKnownCard(userTurnLore(payload, submitted: submitted), knownCard);
  final userC = _stripPublicEntries(userB.out, publicContents);
  final userLore = _tidy(userC.out);

  final lorebookText = mergeLorebookTexts([systemLore, userLore]);
  final removed = [
    ...a.removed,
    if (b.removed.isNotEmpty || userB.removed.isNotEmpty)
      RemovedBlock(
          'knownCard', [...b.removed, ...userB.removed].join('\n')),
    if (c.removed.isNotEmpty || userC.removed.isNotEmpty)
      RemovedBlock('publicLorebook',
          [...c.removed, ...userC.removed].join('\n\n')),
  ];
  return SeparationResult(
    systemContent: systemContent,
    lorebookText: lorebookText,
    removed: removed,
    entries: splitEntries(lorebookText),
  );
}
