/// Fits a tag list into the length a service accepts.
library;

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
