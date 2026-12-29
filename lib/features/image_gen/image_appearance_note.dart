import '../../core/models/character.dart';
import '../../core/models/persona.dart';
import 'image_gen_capabilities.dart';
import 'image_gen_looks.dart';
import 'image_gen_models.dart';
import 'image_gen_people.dart';
import 'services/image_prompt_builder.dart';

final _writesImageTag = RegExp(
  r'data-iig-instruction|\[IMG:GEN',
  caseSensitive: false,
);

/// Whether a model given [instructions] is asked to write an image tag.
bool asksForImageTag(String instructions) =>
    _writesImageTag.hasMatch(instructions);

/// Who the image settings describe in text, and how.
List<({String id, String name, String looks})> _describedPeople(
  ImageGenSettings settings, {
  Character? character,
  Persona? persona,
}) {
  if (!settings.enabled) return const [];
  final takesImages = providerMaxReferences(settings) > 0;
  return [
    if (character != null &&
        settings
            .characterMode(character.id, takesImages: takesImages)
            .sendsText)
      (
        id: characterPersonId(character.id),
        name: character.name,
        looks: settings.characterLooks(character),
      ),
    if (persona != null &&
        settings.personaMode(persona.id, takesImages: takesImages).sendsText)
      (
        id: personaPersonId(persona.id),
        name: persona.name,
        looks: settings.personaLooks(persona, charId: character?.id),
      ),
  ].where((person) => person.looks.isNotEmpty).toList();
}

/// Ids of the people [imageAppearanceNote] tells about. They are kept with the
/// prompt written by it, so a later redraw knows whom it already describes.
List<String> imageAppearanceIds(
  ImageGenSettings settings, {
  Character? character,
  Persona? persona,
}) => [
  for (final person in _describedPeople(
    settings,
    character: character,
    persona: persona,
  ))
    person.id,
];

/// The saved appearance of the character and the persona, for the model that
/// writes the image prompt. It knows the scene, so it can fit the two together;
/// text added to a finished prompt says everything a second time.
///
/// Empty when the image settings send no text about them.
String imageAppearanceNote(
  ImageGenSettings settings, {
  Character? character,
  Persona? persona,
}) {
  final lines = [
    for (final person in _describedPeople(
      settings,
      character: character,
      persona: persona,
    ))
      '- ${person.name}: ${withParticipantNames(person.looks, charName: character?.name, userName: persona?.name).replaceAll(RegExp(r'\s*\n\s*'), ' ')}',
  ];
  if (lines.isEmpty) return '';
  // A block often sends the whole card and tells its model to copy the looks
  // from there without losing a detail, so this has to say which one wins.
  return 'Appearance of the people of this chat for image prompts. For each of '
      'them these lines are the only source of face, hair, eyes, skin and '
      'build. They replace every other description of that person, in a '
      'profile, a card or an earlier image prompt, and they override any other '
      'rule about copying appearance: add no feature that is not written here. '
      'Take only what the picture shows, keeping the wording and any weights. '
      'When several tags say the same or argue with each other, keep the one '
      'or two that say the most, but never shorten the age: "young adult" is '
      'not "adult". The current scene decides hairstyle, '
      'clothes, pose, expression and gaze; leave out whatever here contradicts '
      'it. Someone who is not listed here is described as usual. Say nothing '
      'about someone who is not in the picture.\n${lines.join('\n')}';
}
