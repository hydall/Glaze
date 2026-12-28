import '../../core/models/character.dart';
import '../../core/models/persona.dart';
import 'image_gen_capabilities.dart';
import 'image_gen_models.dart';
import 'services/reference_matcher.dart';

/// Folder of the pictures added to a person. Under `gallery/`, so a backup
/// carries them.
const imagePeopleFolder = 'gallery/image_refs';

String characterPersonId(String charId) => 'char:$charId';
String personaPersonId(String personaId) => 'persona:$personaId';

/// Who is in the picture: what is stored per character and per persona, with
/// the shared switches standing in for anyone the user has not set up.
extension ImageGenPeople on ImageGenSettings {
  ImagePerson person(String id) => people.firstWhere(
    (person) => person.id == id,
    orElse: () => ImagePerson(id: id),
  );

  ImageGenSettings withPerson(ImagePerson person) => copyWith(
    people: [
      for (final it in people)
        if (it.id != person.id) it,
      person,
    ],
  );

  /// How the character travels. Without [takesImages] text stands in for the
  /// pictures.
  ImagePersonMode characterMode(String? charId, {required bool takesImages}) {
    final stored = charId == null
        ? null
        : person(characterPersonId(charId)).mode;
    return _fit(
      stored ??
          (!sendCharAvatar
              ? ImagePersonMode.off
              : sendsCharAvatarImage
              ? ImagePersonMode.image
              : ImagePersonMode.text),
      takesImages,
    );
  }

  /// The persona's counterpart. The shared switch is about its avatar only: a
  /// model that takes none gets its text along with the character's.
  ImagePersonMode personaMode(String? personaId, {required bool takesImages}) {
    final stored = personaId == null
        ? null
        : person(personaPersonId(personaId)).mode;
    final shared = takesImages ? sendUserAvatar : sendCharAvatar;
    return _fit(
      stored ?? (shared ? ImagePersonMode.image : ImagePersonMode.off),
      takesImages,
    );
  }

  /// Pictures of [id] that go with every request, the avatar included.
  int picturesOf(String? id) {
    if (id == null) return 1;
    final it = person(id);
    return it.pictures.length + (it.avatar ? 1 : 0);
  }

  /// Appearance of the character or persona called [name]: their [own] text,
  /// else the description of the library entry whose aliases name them, which
  /// is where a persona (or an older card) used to keep it.
  String appearanceOf(String? name, {String? own, String? charId}) {
    final text = (own ?? '').trim();
    if (text.isNotEmpty) return text;
    final target = normalizeTriggerText(name ?? '');
    if (target.isEmpty) return '';
    for (final ref in referencesFor(charId)) {
      if (!ref.enabled) continue;
      if (!parseReferenceAliases(ref.name).contains(target)) continue;
      final description = ref.description.trim();
      if (description.isNotEmpty) return description;
    }
    return '';
  }

  /// What the active model is told about a person: their [tags] when it reads
  /// the prompt as tags, their [words] otherwise. One stands in for the other.
  String appearanceForModel({required String words, required String tags}) {
    final (first, second) = readsPromptAsTags(this)
        ? (tags, words)
        : (words, tags);
    return first.trim().isNotEmpty ? first.trim() : second.trim();
  }

  /// What the active model is told about [character]. Empty when nobody asked
  /// for it or when the user switched them off by name.
  String characterLooks(Character? character) {
    final stored = character == null
        ? null
        : person(characterPersonId(character.id));
    if (stored?.mode == ImagePersonMode.off) return '';
    return appearanceForModel(
      words: appearanceOf(
        character?.name,
        own: character?.appearance,
        charId: character?.id,
      ),
      tags: stored?.tags ?? '',
    );
  }

  /// The persona's counterpart, in a chat with [charId].
  String personaLooks(Persona? persona, {String? charId}) {
    final stored = persona == null ? null : person(personaPersonId(persona.id));
    if (stored?.mode == ImagePersonMode.off) return '';
    return appearanceForModel(
      words: appearanceOf(
        persona?.name,
        own: stored?.appearance,
        charId: charId,
      ),
      tags: stored?.tags ?? '',
    );
  }

  /// Library entries that apply in a chat with [charId].
  List<ReferenceImage> referencesFor(String? charId) => [
    for (final ref in references)
      if (ref.charId.isEmpty || ref.charId == charId) ref,
  ];
}

ImagePersonMode _fit(ImagePersonMode mode, bool takesImages) =>
    mode.sendsPictures && !takesImages ? ImagePersonMode.text : mode;
