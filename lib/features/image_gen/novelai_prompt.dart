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
