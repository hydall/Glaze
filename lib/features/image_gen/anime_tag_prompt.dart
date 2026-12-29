/// Prompts for anime Stable Diffusion checkpoints served by an images API
/// (Animagine, Illustrious, NoobAI, Pony).
///
/// They read Danbooru tags like NovelAI does, but none of its own syntax:
/// weights, `|` sections and action prefixes would reach them as junk.
library;

import 'image_gen_capabilities.dart';
import 'image_gen_models.dart';
import 'services/image_prompt_builder.dart';
import 'services/negative_prompt_limit.dart';

final _removedTag = RegExp(r'-\d*\.?\d+::[^:]*(?:::|$)');
final _weightMark = RegExp(r'\d*\.?\d*::');
final _actionPrefix = RegExp(
  r'\b(?:source|target|mutual)#',
  caseSensitive: false,
);
final _headcount = RegExp(
  r'^(?:\d+\+?\s*(?:boy|girl|other)s?|multiple (?:boys|girls)|no humans|solo)$',
  caseSensitive: false,
);
final _qualityTag = RegExp(
  r'masterpiece|(?:best|amazing|high) quality|score_\d|(?:high|great) score',
  caseSensitive: false,
);

const _negative =
    'lowres, bad anatomy, bad hands, extra digits, fewer digits, '
    'worst quality, bad quality, low quality, jpeg artifacts, text, signature, '
    'watermark, username';

/// [text] as a list of tags without NovelAI's syntax. A tag with a negative
/// weight asks for its absence, so it is dropped.
List<String> _plainTags(String text) => text
    .replaceAll(_removedTag, '')
    .replaceAll(_weightMark, '')
    .replaceAll(RegExp(r'[{}\[\]]'), '')
    .replaceAll(_actionPrefix, '')
    .split(RegExp(r'\\?\||[,\n]'))
    .map((tag) => tag.trim())
    .where((tag) => tag.isNotEmpty)
    .toList();

/// Puts [style] into [prompt] in the order these models were trained on: who
/// is in the picture, the style, then the scene.
String animeTagPrompt(String prompt, String style) {
  final scene = _plainTags(prompt);
  final people = scene.takeWhile(_headcount.hasMatch).toList();
  return [
    ...people,
    ..._plainTags(style),
    ...scene.skip(people.length),
  ].join(', ');
}

/// The finished [prompt] with the quality tags of the model, and the negative
/// prompt to send with it. The authors of these models put both into every
/// request; a prompt that has quality tags of its own keeps those.
({String prompt, String negative}) animeTagRequest(
  ImageGenSettings settings,
  String prompt,
) {
  final model = imageModelId(settings).toLowerCase();
  final animagine = model.contains('animagine');
  final pony = model.contains('pony');
  final quality = animagine
      ? 'masterpiece, high score, great score, absurdres'
      : pony
      ? 'score_9, score_8_up, score_7_up'
      : 'masterpiece, best quality, very aesthetic, absurdres';
  final scores = animagine
      ? 'low score, bad score, average score'
      : pony
      ? 'score_4, score_5, score_6'
      : '';

  final asked = _plainTags(prompt).map((tag) => tag.toLowerCase()).toSet();
  final lettering = promptAsksForLettering(prompt);
  final seen = <String>{if (lettering) 'text', ...asked};
  final negative = [
    ..._plainTags(settings.activeStyle?.negativePrompt ?? ''),
    ..._plainTags(_negative),
    ..._plainTags(scores),
  ].where((tag) => seen.add(tag.toLowerCase()));
  return (
    prompt: _qualityTag.hasMatch(prompt)
        ? prompt
        : pony
        ? '$quality, $prompt'
        : '$prompt, $quality',
    negative: negativeFor(prompt, negative.join(', ')),
  );
}
