import '../../core/models/character.dart';
import '../../core/models/persona.dart';
import 'image_gen_capabilities.dart';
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
  if (!settings.enabled) return '';
  final takesImages = providerMaxReferences(settings) > 0;
  final people = [
    if (character != null &&
        settings
            .characterMode(character.id, takesImages: takesImages)
            .sendsText)
      (character.name, settings.characterLooks(character)),
    if (persona != null &&
        settings.personaMode(persona.id, takesImages: takesImages).sendsText)
      (persona.name, settings.personaLooks(persona, charId: character?.id)),
  ];
  final lines = [
    for (final (name, looks) in people)
      if (looks.isNotEmpty)
        '- $name: ${withParticipantNames(looks, charName: character?.name, userName: persona?.name).replaceAll(RegExp(r'\s*\n\s*'), ' ')}',
  ];
  if (lines.isEmpty) return '';
  return 'Appearance of the people of this chat for image prompts. When one of '
      'them is in a picture, describe their face, hair, eyes, skin and build '
      'from here, keeping the wording and any weights, and say each feature '
      'only once: do not add the same feature again from another profile. The '
      'current scene decides hairstyle, clothes, pose, expression and gaze; '
      'leave out whatever here contradicts it or is not visible. Say nothing '
      'about someone who is not in the picture.\n${lines.join('\n')}';
}
