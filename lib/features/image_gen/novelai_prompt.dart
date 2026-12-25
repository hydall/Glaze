/// Prompt helpers for NovelAI models.
///
/// NovelAI draws whatever follows `Text:` as letters in the image, so that
/// part has to stay at the very end of the prompt
/// (https://docs.novelai.net/en/image/textrendering).
library;

final _drawnText = RegExp(r'\btext\s*:', caseSensitive: false);
final _trailingSeparators = RegExp(r'[\s,]+$');
final _novelAiModelId = RegExp(
  r'(^|[/:])(novelai|nai)(?=[-_/:.]|$)',
  caseSensitive: false,
);

/// Whether [model] names a NovelAI model, whichever service resells it:
/// `novelai`, `nai-diffusion-4-5-full`, `novelai/nai-diffusion-4-5-full`.
bool isNovelAIModelId(String? model) =>
    _novelAiModelId.hasMatch((model ?? '').trim());

/// Whether [prompt] asks NovelAI to draw a line of text.
bool hasDrawnText(String prompt) => _drawnText.hasMatch(prompt);

/// Adds [tags] to the scene part of [prompt]: at the end, or in front of the
/// `Text:` line when there is one. A `|` before that line starts a character
/// section, and the tags belong to the scene ahead of it.
String addNovelAITags(String prompt, String tags) {
  final text = prompt.trim();
  final added = tags.trim();
  if (added.isEmpty) return text;
  if (text.isEmpty) return added;

  final drawn = _drawnText.firstMatch(text);
  if (drawn == null) {
    return '${text.replaceFirst(_trailingSeparators, '')}, $added';
  }

  final section = text.indexOf('|');
  final end = section >= 0 && section < drawn.start ? section : drawn.start;
  final scene = text.substring(0, end).replaceFirst(_trailingSeparators, '');
  final gap = text.substring(scene.length, end);
  return '${scene.isEmpty ? '' : '$scene, '}$added'
      '${gap.isEmpty ? ' ' : gap}${text.substring(end)}';
}

/// Opening tags of the block a model tends to write after the line; nobody
/// says these out loud.
final _knownTag = RegExp(
  r'^[\[{(\d.:]*\s*(masterpiece|(best|amazing|high|great) quality|'
  r'very aesthetic|absurdres|highres|no text|\d\+?(boy|girl|other)s?|'
  r'(male|female) focus|solo|speech bubble|(upper|full) body|close-up|'
  r'cowboy shot|looking at (viewer|another)|depth of field|'
  r'(cinematic|dramatic|soft|warm) lighting)\b',
  caseSensitive: false,
);
final _quoted = RegExp(
  r'^(\s*(?:"[^"]*"|«[^»]*»|“[^”]*”|„[^“”]*[“”]))([\s\S]*)$',
);
final _latin = RegExp(r'[a-z]', caseSensitive: false);
final _otherScript = RegExp(r'[^\x00-\u024F\u2000-\u206F\s]');

/// Moves tags the model wrote behind a `Text:` line in front of it, within
/// the same `|` section, so they are not drawn along with the line.
///
/// The end of the line is only certain in three cases: it is quoted; it is in
/// another script than the Latin tags after it; or a tag nobody would say
/// aloud follows it. Anything else is left as written — cutting a spoken line
/// short is worse than a stray tag.
String moveTagsBeforeDrawnText(String prompt) {
  if (!hasDrawnText(prompt)) return prompt;
  return prompt.split('|').map(_cleanSection).join('|');
}

String _cleanSection(String section) {
  final starts = _drawnText.allMatches(section).toList();
  if (starts.isEmpty) return section;

  final lines = StringBuffer();
  final moved = <String>[];
  for (var i = 0; i < starts.length; i++) {
    final end = i + 1 < starts.length ? starts[i + 1].start : section.length;
    final body = section.substring(starts[i].end, end);
    final cut = _spokenLength(body);
    final tags = body
        .substring(cut)
        .replaceFirst(RegExp(r'^[\s,.;]+'), '')
        .replaceFirst(_trailingSeparators, '');
    lines.write(section.substring(starts[i].start, starts[i].end));
    if (tags.isEmpty) {
      lines.write(body);
      continue;
    }
    moved.add(tags);
    lines.write(
      body.substring(0, cut).replaceFirst(_trailingSeparators, ''),
    );
    // Keep the gap in front of whatever comes next.
    lines.write(
      body.substring(body.replaceFirst(_trailingSeparators, '').length),
    );
  }
  if (moved.isEmpty) return section;

  final before = section.substring(0, starts.first.start);
  final scene = before.replaceFirst(_trailingSeparators, '');
  final gap = before.substring(scene.length);
  final tags = moved.join(', ');
  return scene.isEmpty
      ? '$before$tags, $lines'
      : '$scene, $tags${gap.isEmpty ? ' ' : gap}$lines';
}

/// How much of [body], the text after `Text:`, is the spoken line.
int _spokenLength(String body) {
  final quoted = _quoted.firstMatch(body);
  if (quoted != null) return quoted.group(1)!.length;

  final parts = RegExp(r'[^,\n]+').allMatches(body).toList();
  if (parts.length < 2) return body.length;
  // The first part always belongs to the line.
  for (var i = 1; i < parts.length; i++) {
    if (_knownTag.hasMatch(parts[i].group(0)!.trim())) return parts[i].start;
  }
  if (!_otherScript.hasMatch(parts.first.group(0)!)) return body.length;
  var cut = body.length;
  for (var i = parts.length - 1; i > 0; i--) {
    final part = parts[i].group(0)!;
    if (_otherScript.hasMatch(part)) break;
    if (_latin.hasMatch(part)) cut = parts[i].start;
  }
  return cut;
}
