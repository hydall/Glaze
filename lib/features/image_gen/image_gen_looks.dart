import '../../core/models/character.dart';
import '../../core/models/persona.dart';
import 'image_gen_models.dart';
import 'image_gen_people.dart';

/// The saved appearance of the people of a chat.
extension ImageGenLooks on ImageGenSettings {
  /// What the active model is told about [character]. Empty when nobody asked
  /// for it or when the user switched them off by name.
  String characterLooks(Character? character) {
    final stored = character == null
        ? null
        : person(characterPersonId(character.id));
    if (stored?.mode == ImagePersonMode.off) return '';
    return appearanceForModel(
      stored,
      appearanceOf(
        character?.name,
        own: character?.appearance,
        charId: character?.id,
      ),
    );
  }

  /// The persona's counterpart, in a chat with [charId].
  String personaLooks(Persona? persona, {String? charId}) {
    final stored = persona == null ? null : person(personaPersonId(persona.id));
    if (stored?.mode == ImagePersonMode.off) return '';
    return appearanceForModel(
      stored,
      appearanceOf(persona?.name, own: stored?.appearance, charId: charId),
    );
  }
}
