/// Style resolution and final-prompt assembly.
///
/// Ported from https://github.com/0xl0cal/sillyimages (`src/parser.js`):
/// the `[STYLE: ...]` block, the reference-description blocks and the per-image
/// labels sent alongside reference images.
library;

import '../anime_tag_prompt.dart';
import '../image_gen_capabilities.dart';
import '../image_gen_models.dart';

final _styleBlockRegex = RegExp(
  r'\[\s*style\s*:\s*[^\]]*\]',
  caseSensitive: false,
);

/// Puts `[STYLE: value]` in front of the prompt, replacing a style block the
/// model may have written itself (extra ones are dropped). An empty style
/// leaves the prompt untouched.
String injectStyleBlock(String prompt, String styleValue) {
  final normalizedPrompt = prompt.trim();
  final normalizedStyle = styleValue.trim();
  if (normalizedStyle.isEmpty) return normalizedPrompt;

  final styleBlock = '[STYLE: $normalizedStyle]';
  if (normalizedPrompt.isEmpty) return styleBlock;

  if (_styleBlockRegex.hasMatch(normalizedPrompt)) {
    var replacedFirst = false;
    return normalizedPrompt.replaceAllMapped(_styleBlockRegex, (_) {
      if (replacedFirst) return '';
      replacedFirst = true;
      return styleBlock;
    }).trim();
  }

  return '$styleBlock\n\n$normalizedPrompt'.trim();
}

final _edgeSeparators = RegExp(r'^[\s,]+|[\s,]+$');

/// Puts the style in front of the prompt as the first tags of it, with no
/// `[STYLE: ...]` wrapper. A style block the model wrote itself gives way to
/// [styleValue], or is unwrapped when that is empty.
///
/// For models that read the whole prompt as tags: the wrapper would reach the
/// sampler as literal tokens (`[STYLE:`, `]`) instead of steering the image,
/// and square brackets weaken what is inside them. Tags are told apart by
/// commas, so a line break would run the last style tag into the scene.
String injectPlainStyle(String prompt, String styleValue) {
  var style = styleValue.replaceAll(_edgeSeparators, '');
  if (style.isEmpty) {
    final written = _styleBlockRegex.firstMatch(prompt)?.group(0) ?? '';
    style = written
        .replaceAll(RegExp(r'^[^:]*:|\]$'), '')
        .replaceAll(_edgeSeparators, '');
    if (written.isEmpty) return prompt.trim();
  }
  final scene = prompt
      .replaceAll(_styleBlockRegex, '')
      .replaceAll(_edgeSeparators, '');
  if (style.isEmpty) return scene;
  if (scene.isEmpty) return style;
  // A style written as a sentence already ends itself.
  return RegExp(r'[.!?]$').hasMatch(style) ? '$style $scene' : '$style, $scene';
}

/// The style library wins over the style the model wrote into the tag; with
/// "no style" selected ([ImageGenSettings.activeStyleId] empty) the tag's own
/// style is used.
String resolveEffectiveStyle(String? tagStyle, ImageGenSettings settings) {
  final libraryStyle = settings.activeStyle?.value.trim() ?? '';
  if (libraryStyle.isNotEmpty) return libraryStyle;
  return (tagStyle ?? '').trim();
}

/// The active style's negative prompt appended to [base] — the provider's own
/// negative stays as the base and the style adds to it. Returns [base]
/// unchanged when no style is active or it carries no negative prompt.
String resolveEffectiveNegativePrompt(String base, ImageGenSettings settings) {
  final styleNegative = settings.activeStyle?.negativePrompt.trim() ?? '';
  if (styleNegative.isEmpty) return base;
  final trimmedBase = base.trim();
  if (trimmedBase.isEmpty) return styleNegative;
  return '$trimmedBase, $styleNegative';
}

/// The negative prompt for the selected Naistera model: the chosen NovelAI
/// preset, the user's own text, then the style's. Empty when the model takes
/// none.
String naisteraNegativePrompt(ImageGenSettings settings) {
  if (!settings.naisteraSupportsNegativePrompt) return '';
  final own = resolveEffectiveNegativePrompt(
    settings.naisteraNegativePrompt,
    settings,
  );
  if (!NaisteraConstants.isNovelAIModel(settings.naisteraModel)) return own;
  return NovelAIConstants.resolveNegativePrompt(
    model: NaisteraConstants.novelAIModelFor(settings.naisteraModel),
    presetId: settings.naisteraGeneration.ucPreset,
    userNegative: own,
  );
}

/// Text block describing every matched library reference, so the model can
/// keep characters and items visually consistent.
String buildReferenceDescriptionsBlock(List<Map<String, String>> references) {
  final items = <String>[];
  for (final ref in references) {
    if (ref['source'] != 'additional') continue;
    final name = (ref['name'] ?? '').trim();
    final description = (ref['description'] ?? '').trim();
    final line = name.isNotEmpty && description.isNotEmpty
        ? '$name: $description'
        : (description.isNotEmpty ? description : name);
    if (line.isNotEmpty) items.add('- $line');
  }
  if (items.isEmpty) return '';
  return 'Reference descriptions (use these to keep characters and items '
      'visually consistent):\n${items.join('\n')}';
}

/// Text block describing the character / persona avatars that are being sent.
String buildAvatarDescriptionsBlock(List<Map<String, String>> references) {
  final lines = <String>[];
  for (var i = 0; i < references.length; i++) {
    final source = references[i]['source'];
    if (source != 'char' && source != 'user') continue;
    final description = (references[i]['description'] ?? '').trim();
    if (description.isEmpty) continue;
    final label = source == 'char' ? '{{char}} avatar' : '{{user}} avatar';
    lines.add('- Reference ${i + 1} ($label): $description');
  }
  if (lines.isEmpty) return '';
  return 'Character reference descriptions:\n${lines.join('\n')}';
}

/// Appearance descriptions of {{char}} / {{user}} as a prompt block.
///
/// Ported from https://github.com/0xl0cal/sillyimages
/// (`buildCharacterDescriptionPromptBlock`). In [CharacterDescriptionsMode.asIs]
/// only characters whose avatar is *not* among [references] are described —
/// the ones that are sent already carry their description next to the image.
/// [CharacterDescriptionsMode.characterPrompt] describes both regardless and
/// emits NovelAI character-prompt lines, persona first. [plain] drops the
/// heading and the `{{char}}:` labels in "as is" mode, for a model that reads
/// the prompt as tags and would draw them.
String buildCharacterDescriptionPromptBlock({
  required CharacterDescriptionsMode mode,
  required List<Map<String, String>> references,
  String charDescription = '',
  String userDescription = '',
  bool plain = false,
}) {
  if (mode == CharacterDescriptionsMode.none) return '';

  final sentSources = references
      .map((ref) => ref['source'] ?? '')
      .where((source) => source.isNotEmpty)
      .toSet();
  final asCharacterPrompt = mode == CharacterDescriptionsMode.characterPrompt;

  final char = asCharacterPrompt || !sentSources.contains('char')
      ? charDescription.trim()
      : '';
  final user = asCharacterPrompt || !sentSources.contains('user')
      ? userDescription.trim()
      : '';

  if (asCharacterPrompt) {
    final lines = [
      user,
      char,
    ].where((line) => line.isNotEmpty).map((line) => '\\| $line');
    return lines.join('\n');
  }

  if (plain) {
    return [char, user].where((line) => line.isNotEmpty).join('\n');
  }

  final lines = <String>[
    if (char.isNotEmpty) '- {{char}}: $char',
    if (user.isNotEmpty) '- {{user}}: $user',
  ];
  return lines.isEmpty ? '' : 'Character descriptions:\n${lines.join('\n')}';
}

String appendPromptBlock(String prompt, String block) {
  final text = block.trim();
  if (text.isEmpty) return prompt;
  return '$prompt\n\n$text'.trim();
}

final _lettering = RegExp(
  r'\btext\s*:|\b(speech|thought) bubble|\bcomic\b|«[^»]+»|“[^”]+”|"[^"]+"',
  caseSensitive: false,
);

/// Whether the picture is meant to carry written words: a speech line, a
/// bubble or a comic page. Such a prompt often ends with the words to write.
bool promptAsksForLettering(String prompt) => _lettering.hasMatch(prompt);

/// Adds a [block] of notes about people and references to [prompt]. They
/// normally follow the scene; when the scene asks for lettering they go in
/// front of it, or the model writes them out right after the spoken line.
String addReferenceNotes(
  String prompt,
  String block, {
  required bool lettering,
}) {
  final text = block.trim();
  if (text.isEmpty || !lettering) return appendPromptBlock(prompt, text);
  return '$text\n\n$prompt'.trim();
}

/// Tells a picture with lettering which words are not part of it.
const referenceNotesNotLettering =
    '[Reference names, labels and descriptions only tell you who and what to '
    'draw. Never write them in the image: the only text to draw is the text '
    'the scene asks for.]';

/// Replaces `{{char}}` / `{{user}}` with the participants' names.
///
/// The final prompt goes to an image model verbatim, and a literal
/// `{{char}}` names nobody. A missing name falls back to a plain noun.
String withParticipantNames(
  String prompt, {
  String? charName,
  String? userName,
}) {
  String nameOr(String? name, String fallback) {
    final trimmed = (name ?? '').trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }

  return prompt
      .replaceAll(
        RegExp(r'\{\{char\}\}', caseSensitive: false),
        nameOr(charName, 'the character'),
      )
      .replaceAll(
        RegExp(r'\{\{user\}\}', caseSensitive: false),
        nameOr(userName, 'the user'),
      );
}

final _weightMark = RegExp(r'-?\d*\.?\d*::|[{}\[\]]');

/// `Avoid: glasses, hat` — the active style's negative prompt for a model that
/// has no other way to get it ([readsNegativeInPrompt]). Empty when there is
/// nothing to avoid.
String negativePromptLine(ImageGenSettings settings) {
  if (!readsNegativeInPrompt(settings)) return '';
  final seen = <String>{};
  final items = [
    for (final part
        in (settings.activeStyle?.negativePrompt ?? '')
            .replaceAll(_weightMark, '')
            .split(RegExp(r'[,\n]')))
      if (part.trim() case final item
          when item.isNotEmpty && seen.add(item.toLowerCase()))
        item,
  ];
  return items.isEmpty ? '' : 'Avoid: ${items.join(', ')}';
}

/// Assembles style block + prompt + reference descriptions + what to avoid.
/// The descriptions
/// are left out for a provider that would draw them
/// ([providerReadsReferenceText]).
/// [wrapStyle] false keeps the style as a plain prefix — see
/// [injectPlainStyle]. A local Stable Diffusion backend always gets it so, and
/// an anime checkpoint gets it among its tags ([animeTagPrompt]).
String buildFinalGenerationPrompt({
  required String prompt,
  required String? tagStyle,
  required ImageGenSettings settings,
  List<Map<String, String>> references = const [],
  bool wrapStyle = true,
}) {
  final style = resolveEffectiveStyle(tagStyle, settings);
  final lettering = promptAsksForLettering(prompt);
  // Without a library style the one written into the prompt is unwrapped.
  var fullPrompt = drawsWithAnimeTags(settings)
      ? style.isEmpty
            ? animeTagPrompt(injectPlainStyle(prompt, ''), '')
            : animeTagPrompt(prompt.replaceAll(_styleBlockRegex, ''), style)
      : wrapStyle && !isLocalDiffusion(settings.apiType)
      ? injectStyleBlock(prompt, style)
      : injectPlainStyle(prompt, style);
  if (settings.sendRefDescriptions && providerReadsReferenceText(settings)) {
    fullPrompt = addReferenceNotes(
      fullPrompt,
      buildReferenceDescriptionsBlock(references),
      lettering: lettering,
    );
    fullPrompt = addReferenceNotes(
      fullPrompt,
      buildAvatarDescriptionsBlock(references),
      lettering: lettering,
    );
  }
  return addReferenceNotes(
    fullPrompt,
    negativePromptLine(settings),
    lettering: lettering,
  );
}

/// Prefixes the critical "copy these appearances" instruction when at least
/// one reference image is attached, the instruction is enabled and the
/// provider reads it ([providerReadsReferenceText]).
String withReferenceInstruction(
  String prompt,
  ImageGenSettings settings, {
  required bool hasReferences,
}) {
  if (!hasReferences || !providerReadsReferenceText(settings)) return prompt;
  final instruction = settings.effectiveRefInstruction;
  if (instruction.isEmpty) return prompt;
  return '$instruction\n\n$prompt';
}

/// Positional reference labels for rout.my, which sends every reference as a
/// bare image without a per-image caption: the prompt has to state which
/// picture is whom before the scene description.
String imagePromptWithReferenceLabels(
  String prompt,
  List<Map<String, String>> references,
) {
  if (references.isEmpty) return prompt;
  final labels = <String>[];
  for (var i = 0; i < references.length; i++) {
    final rawName = references[i]['name']?.trim() ?? '';
    if (rawName.isEmpty || rawName == 'context') continue;
    final name = rawName
        .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
        .replaceAll('"', "'");
    labels.add('Reference image ${i + 1} shows "$name".');
  }
  if (labels.isEmpty) return prompt;
  return '${labels.join(' ')} Preserve these exact identities and assign each '
      'person the role and position stated in the prompt.\n\n$prompt';
}

/// `Reference 1: red-haired mage` — inline label for chat-completion providers.
String referenceTextLabel(int index, String? description) {
  final text = (description ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? '' : 'Reference $index: $text';
}

/// `IMAGE_1: red-haired mage` — inline label for Gemini `generateContent`.
String geminiImageLabel(int index, String? description) {
  final text = (description ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? '' : 'IMAGE_$index: $text';
}
