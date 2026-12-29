/// Character prompts of NovelAI V4 and later.
///
/// These models take the scene and every character apart, which keeps the hair
/// or the outfit of one person off the others. In a prompt the parts are
/// written behind each other with `|` between them, the scene first
/// (https://docs.novelai.net/en/image/multiplecharacters).
library;

/// A person whose appearance has to reach the picture.
typedef NovelAIPerson = ({String name, String appearance});

/// `|`, or `\|` as Glaze and SillyTavern extensions write it. The emoticon
/// tags (`:|`, `|_|`) and the `||a|b||` randomizer are not separators.
final _separator = RegExp(r'(?<![:;=|_\\])\\?\|(?![|_])');
final _drawnText = RegExp(r'\btext\s*:', caseSensitive: false);
final _edges = RegExp(r'^[\s,]+|[\s,]+$');
final _headcount = RegExp(
  r'(\d+)\+?\s?(?:girl|boy|other)s?\b',
  caseSensitive: false,
);

/// Splits [prompt] into the scene and its characters. Characters past [max]
/// are kept as part of the scene.
({String scene, List<String> characters}) splitNovelAICharacters(
  String prompt, {
  required int max,
}) {
  if (prompt.contains('||')) return (scene: prompt.trim(), characters: []);
  final parts = prompt.split(_separator);
  final characters = [
    for (final part in parts.skip(1))
      if (part.replaceAll(_edges, '') case final text when text.isNotEmpty)
        text,
  ];
  var scene = parts.first.trim();
  for (final extra in characters.skip(max)) {
    scene = _addTags(scene, extra);
  }
  return (scene: scene, characters: characters.take(max).toList());
}

/// Whether [prompt] asks NovelAI to draw a line of text.
bool asksForDrawnText(String prompt) => _drawnText.hasMatch(prompt);

/// What a description of someone's looks is made of. A bare word is not one:
/// "wind in hair", "tall buildings" and "lean against wall" are the scene.
final _hair = RegExp(
  r'\b(?:black|white|blond|blonde|brown|red|copper|auburn|ginger|silver|gr[ae]y|platinum|golden|blue|pink|purple|violet|green|orange|aqua|teal|chestnut|raven|dark|light|multicolored|two-tone|streaked|long|short|medium|shoulder-length|waist-length)'
  r'(?:[- ](?!(?:her|his|their|the|an?|in|on|of|and|with|my|your)\b)\w+)?[- ]hair(?:ed)?\b'
  r'(?![- ](?:ribbon|bow|band|clip|pin|ornament|tie|flower|stick|brush|accessor))'
  r'|\b(?:bald|redhead|brunette)\b',
  caseSensitive: false,
);
final _eyes = RegExp(
  r'\b(?:blue|green|gr[ae]y|brown|hazel|amber|black|red|golden|yellow|violet|purple|pink|aqua|orange|silver)(?:[- ]\w+)? eyes\b',
  caseSensitive: false,
);
final _skin = RegExp(
  r'\b(?:pale|fair|light|dark|tan|tanned|olive|brown)(?:[- ]\w+)? skin\b|\bfreckles\b',
  caseSensitive: false,
);

/// The build of a body, as a tag of its own.
final _build = RegExp(
  r'^(?:very )?(?:(?:slim|slender|lean|skinny|petite|stocky|muscular|curvy|plump|tall)(?: (?:build|body|figure|frame|physique|man|woman|male|female|boy|girl))?|broad[- ]shouldered|(?:broad|narrow) shoulders)$',
  caseSensitive: false,
);
final _weights = RegExp(r'-?\d*\.?\d*::|[{}\[\]()]');

/// Whether [part] already says what its person looks like. One feature is not
/// enough: "blue eyes" may be all that a close-up says.
bool _describesLooks(String part) {
  final tags = part.replaceAll(_weights, '').split(RegExp(r'[,\n]'));
  final features = [
    for (final feature in [_hair, _eyes, _skin]) feature.hasMatch(part),
    tags.any((tag) => _build.hasMatch(tag.trim())),
  ];
  return features.where((found) => found).length > 1;
}

/// Whether [prompt] already describes the person called [name].
///
/// With character parts it is the one that names them. When the parts carry no
/// such name but every one of them is a finished description, there is nobody
/// left to describe, unless the scene counts more people than it has parts.
/// A prompt in one piece is only clear about a single person:
/// with more, nothing says whose hair it is.
bool describesPerson(String prompt, String name) {
  final split = splitNovelAICharacters(prompt, max: 1 << 20);
  final parts = split.characters;
  if (parts.isEmpty) {
    return _peopleIn(split.scene) == 1 && _describesLooks(split.scene);
  }
  final own = parts.where((part) => _names(part, name.trim())).firstOrNull;
  if (own != null) return _describesLooks(own);
  if ((_peopleIn(split.scene) ?? 0) > parts.length) return false;
  return parts.every(_describesLooks);
}

/// Puts the appearance of [people] into [prompt].
///
/// Someone the prompt already gives a character part gets the text there,
/// found by name. Without any such parts everyone gets one. Where a new part
/// would add a person the scene does not have, the text joins the scene.
String addNovelAIPeople(String prompt, List<NovelAIPerson> people) {
  final described = [
    for (final person in people)
      if (_oneLine(person.appearance) case final text when text.isNotEmpty)
        (name: person.name.trim(), appearance: text),
  ];
  if (described.isEmpty) return prompt.trim();

  // The limit is the provider's business, it knows the model.
  final split = splitNovelAICharacters(prompt, max: 1 << 20);
  var scene = split.scene;
  final parts = [...split.characters];
  final count = _peopleIn(scene);
  final addParts =
      parts.isEmpty &&
      !prompt.contains('||') &&
      (count == null || count >= described.length);

  for (final person in described) {
    final own = parts.indexWhere((part) => _names(part, person.name));
    if (addParts) {
      parts.add(person.appearance);
    } else if (own >= 0) {
      parts[own] = _addTags(parts[own], person.appearance);
    } else {
      scene = _addTags(scene, person.appearance);
    }
  }
  return [scene, ...parts].join('\n| ');
}

/// How many people the tags of [scene] count, or null when they do not say.
int? _peopleIn(String scene) {
  final text = scene.toLowerCase();
  if (RegExp(r'\bno humans\b').hasMatch(text)) return 0;
  if (RegExp(r'\bsolo\b(?! focus)').hasMatch(text)) return 1;
  final counts = _headcount.allMatches(text).map((m) => int.parse(m.group(1)!));
  return counts.isEmpty ? null : counts.reduce((a, b) => a + b);
}

bool _names(String part, String name) {
  if (name.isEmpty) return false;
  bool has(String word) => RegExp(
    '(?<![\\p{L}\\p{N}])${RegExp.escape(word)}(?![\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  ).hasMatch(part);
  final first = name.split(RegExp(r'\s+')).first;
  return has(name) || (first.length > 2 && has(first));
}

/// Adds [tags] to the end of [part], but ahead of a `Text:` line: NovelAI
/// draws whatever follows that one.
String _addTags(String part, String tags) {
  final end = _drawnText.firstMatch(part)?.start ?? part.length;
  final before = part.substring(0, end).replaceAll(_edges, '');
  final after = part.substring(end).trim();
  return [
    if (before.isEmpty) tags else '$before, $tags',
    if (after.isNotEmpty) after,
  ].join('\n');
}

String _oneLine(String text) => text
    .replaceAll(_separator, ',')
    .replaceAll('||', ',')
    .replaceAll(RegExp(r'\s*,?\s*\n\s*'), ', ')
    .replaceAll(_edges, '');
