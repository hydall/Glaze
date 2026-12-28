/// Fits a negative prompt to the prompt and to the length a service accepts.
library;

/// A comic page, asked for by a tag of its own: `comic`, `4koma`, `2 panels`.
final _comicPage = RegExp(
  r'(?:^|[,|.:\n({\[])\s*(?:comic(?: page| strip)?|\d+koma|(?:multiple|\d+) panels)'
  r'\s*(?=[,|.:\n)}\]]|$)',
  caseSensitive: false,
);

/// A line to draw: `Text: …`, or words in guillemets.
final _lettering = RegExp(r'\btext\s*:(?!:)|«', caseSensitive: false);

final _bansPage = RegExp(
  r'^(?:comic|manga|\d*koma|(?:multiple )?panels?|multiple views|split screen|'
  r'collage|(?:white )?blank page)$',
);
final _bansLettering = RegExp(
  r'^(?:(?:english |russian |japanese )?text|writing|captions?|dialogue|'
  r'speech bubbles?)$',
);

/// The start of a NovelAI weight group: `1.5::bad hands, blurry::`.
final _weightStart = RegExp(r'-?\d*\.?\d+::');

const _brackets = {'(': ')', '[': ']', '{': '}'};

/// [negative] as it is when it has at most [maxLength] characters. A longer
/// one loses its repeated tags and, if that is not enough, whole tags from the
/// end.
///
/// A prompt that already fits is never touched, so this only changes requests
/// the service would have refused.
String fitNegativePrompt(String negative, int maxLength) {
  if (negative.runes.length <= maxLength) return negative;

  final seen = <String>{};
  final kept = StringBuffer();
  var length = 0;
  for (final tag in _splitTags(negative)) {
    // `bad_hands` and `Bad hands` are the same tag. A weight makes another.
    final key = tag.toLowerCase().replaceAll(RegExp(r'[_\s]+'), ' ');
    if (!seen.add(key)) continue;
    final separator = length == 0 ? '' : ', ';
    final added = separator.length + tag.runes.length;
    if (length + added > maxLength) {
      if (length > 0) break;
      final cut = _cutPiece(tag, maxLength);
      if (cut.isNotEmpty) return cut;
      // A group longer than the limit cannot be sent at all; the rest can.
      continue;
    }
    kept.write('$separator$tag');
    length += added;
  }
  return kept.toString();
}

/// The start of [piece], one tag longer than [maxLength]. A cut that would
/// land inside a group moves to before it, so the result may be empty.
String _cutPiece(String piece, int maxLength) {
  final cut = String.fromCharCodes(piece.runes.take(maxLength)).length;
  var i = 0;
  while (i < cut) {
    final end = _groupEnd(piece, i) ?? i + 1;
    if (end > cut) return piece.substring(0, i).trim();
    i = end;
  }
  return piece.substring(0, cut).trim();
}

/// [negative] without what [prompt] itself asks for: a comic page is not drawn
/// with `multiple views` and `blank page` banned, nor its lines with `text`.
///
/// Only those tags go. A negative that bans nothing of the kind comes back as
/// it was written.
String negativeFor(String prompt, String negative) {
  final page = _comicPage.hasMatch(prompt);
  final lettering = _lettering.hasMatch(prompt);
  if (!page && !lettering) return negative;
  return _withoutTags(
    negative,
    (tag) =>
        page && _bansPage.hasMatch(tag) ||
        lettering && _bansLettering.hasMatch(tag),
  );
}

String _withoutTags(String text, bool Function(String tag) drop) {
  final tags = _splitTags(text);
  final kept = <String>[];
  for (final tag in tags) {
    final group = _groupEnd(tag, 0) == tag.length;
    if (!group) {
      final key = tag
          .toLowerCase()
          // `text:1.3` inside round brackets is a weight.
          .replaceFirst(RegExp(r':\d*\.?\d+$'), '')
          .replaceAll(RegExp(r'[_\s]+'), ' ');
      if (!drop(key)) kept.add(tag);
      continue;
    }
    final weight = _weightStart.matchAsPrefix(tag);
    final (start, end) = weight == null
        ? (1, tag.length - 1)
        : (weight.end, tag.length - 2);
    final inner = _withoutTags(tag.substring(start, end), drop);
    if (inner.isEmpty) continue;
    kept.add('${tag.substring(0, start)}$inner${tag.substring(end)}');
  }
  final result = kept.join(', ');
  return result == tags.join(', ') ? text : result;
}

/// Splits on commas, keeping a weight group or a bracketed group whole: cut in
/// half, it would lose its closing mark and change the weight of what follows.
/// A mark that is never closed groups nothing.
List<String> _splitTags(String text) {
  final tags = <String>[];
  void add(int start, int end) {
    final tag = text.substring(start, end).trim();
    if (tag.isNotEmpty) tags.add(tag);
  }

  var start = 0;
  var i = 0;
  while (i < text.length) {
    if (text[i] == ',') {
      add(start, i);
      start = ++i;
      continue;
    }
    i = _groupEnd(text, i) ?? i + 1;
  }
  add(start, text.length);
  return tags;
}

/// The index after the group that opens at [i], or null when none does.
int? _groupEnd(String text, int i) {
  final weight = _weightStart.matchAsPrefix(text, i);
  if (weight != null) {
    final close = text.indexOf('::', weight.end);
    return close < 0 ? null : close + 2;
  }
  final open = text[i];
  final close = _brackets[open];
  if (close == null) return null;
  var depth = 0;
  for (var j = i; j < text.length; j++) {
    if (text[j] == open) depth++;
    if (text[j] == close && --depth == 0) return j + 1;
  }
  return null;
}
