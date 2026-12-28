import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/character.dart';
import '../../../core/models/persona.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/state/db_provider.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/utils/platform_paths.dart';
import '../image_gen_capabilities.dart';
import '../image_gen_models.dart';
import '../image_gen_people.dart';
import 'image_person_card.dart';

/// What the picture picker returns for "the avatar" instead of a data URL.
const imagePersonAvatarChoice = 'avatar';

/// The cards of the chat's character and persona in the image-gen sheet.
class ImagePeopleCards extends ConsumerStatefulWidget {
  const ImagePeopleCards({
    super.key,
    required this.settings,
    required this.character,
    required this.persona,
    required this.onUpdate,
    required this.pickImage,
  });

  final ImageGenSettings settings;
  final Character? character;
  final Persona? persona;

  /// Applies a change to the settings as they are at that moment.
  final void Function(ImageGenSettings Function(ImageGenSettings latest))
  onUpdate;

  /// A data URL, [imagePersonAvatarChoice], or null when cancelled.
  final Future<String?> Function({bool offerAvatar}) pickImage;

  @override
  ConsumerState<ImagePeopleCards> createState() => _ImagePeopleCardsState();
}

class _ImagePeopleCardsState extends ConsumerState<ImagePeopleCards> {
  // The character's appearance belongs to its card, which is not rewritten on
  // every keystroke.
  static const _appearanceDelay = Duration(milliseconds: 500);
  late final CharactersNotifier _characters;
  Timer? _appearanceTimer;
  String? _appearance;
  bool _appearanceUnsaved = false;

  @override
  void initState() {
    super.initState();
    _characters = ref.read(charactersProvider.notifier);
  }

  @override
  void dispose() {
    _saveAppearance();
    super.dispose();
  }

  void _saveAppearance() {
    _appearanceTimer?.cancel();
    final id = widget.character?.id;
    final text = _appearance;
    if (!_appearanceUnsaved || text == null || id == null) return;
    _appearanceUnsaved = false;
    unawaited(
      _characters.mutate(id, (card) => card.copyWith(appearance: text)),
    );
  }

  void _save(String id, ImagePerson Function(ImagePerson latest) change) =>
      widget.onUpdate(
        (settings) => settings.withPerson(change(settings.person(id))),
      );

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final takesImages = providerMaxReferences(settings) > 0;
    final character = widget.character;
    final persona = widget.persona;
    return Column(
      children: [
        if (character != null)
          _card(
            person: settings.person(characterPersonId(character.id)),
            mode: settings.characterMode(
              character.id,
              takesImages: takesImages,
            ),
            wantedMode: settings.characterMode(character.id, takesImages: true),
            takesImages: takesImages,
            name: character.name,
            role: 'imggen_person_role_char'.tr(),
            savedFor: 'imggen_person_saved_char'.tr(args: [character.name]),
            avatarPath: character.avatarPath,
            appearance:
                _appearance ??
                settings.appearanceOf(
                  character.name,
                  own: character.appearance,
                  charId: character.id,
                ),
            withAppearance: (person, text) {
              _appearance = text;
              _appearanceUnsaved = true;
              _appearanceTimer?.cancel();
              _appearanceTimer = Timer(_appearanceDelay, _saveAppearance);
              return person;
            },
          ),
        if (persona != null)
          _card(
            person: settings.person(personaPersonId(persona.id)),
            mode: settings.personaMode(persona.id, takesImages: takesImages),
            wantedMode: settings.personaMode(persona.id, takesImages: true),
            takesImages: takesImages,
            name: persona.name,
            role: 'imggen_person_role_user'.tr(),
            savedFor: 'imggen_person_saved_user'.tr(args: [persona.name]),
            avatarPath: persona.avatarPath,
            appearance: settings.appearanceOf(
              persona.name,
              own: settings.person(personaPersonId(persona.id)).appearance,
              charId: character?.id,
            ),
            withAppearance: (person, text) => person.copyWith(appearance: text),
          ),
      ],
    );
  }

  Widget _card({
    required ImagePerson person,
    required ImagePersonMode mode,
    required ImagePersonMode wantedMode,
    required bool takesImages,
    required String name,
    required String role,
    required String savedFor,
    required String? avatarPath,
    required String appearance,
    required ImagePerson Function(ImagePerson person, String text)
    withAppearance,
  }) {
    final id = person.id;
    // Adding a picture is choosing to send it, unless they are switched off.
    // Someone not set up yet follows the shared switches: [wantedMode], the
    // mode under a model that takes pictures.
    ImagePerson withPictures(ImagePerson next) =>
        switch (next.mode ?? wantedMode) {
          ImagePersonMode.off when next.mode == null => next.copyWith(
            mode: ImagePersonMode.image,
          ),
          ImagePersonMode.text => next.copyWith(mode: ImagePersonMode.both),
          _ => next,
        };

    return ImagePersonCard(
      key: ValueKey(id),
      name: name,
      role: role,
      savedFor: savedFor,
      avatarPath: avatarPath,
      person: person,
      mode: mode,
      takesImages: takesImages,
      look: widget.settings.lookOf(person, appearance),
      readsTags: readsPromptAsTags(widget.settings),
      noPicturesNote: noPicturesNoteKey(widget.settings).tr(),
      appearance: appearance,
      onChanged: (next) => _save(id, (_) => next),
      onLookChanged: (look) => _save(
        id,
        (latest) => widget.settings.withLook(
          // Switching someone on here says nothing about their pictures.
          takesImages || mode.sendsText
              ? latest
              : latest.copyWith(mode: ImagePersonMode.text),
          look,
          keepMode: !takesImages,
        ),
      ),
      onAppearanceChanged: (text) =>
          _save(id, (latest) => withAppearance(latest, text)),
      onTagsChanged: (text) =>
          _save(id, (latest) => latest.copyWith(tags: text)),
      onAddPicture: () async {
        final image = await widget.pickImage(
          offerAvatar: !person.avatar && (avatarPath ?? '').isNotEmpty,
        );
        if (image == null || !mounted) return;
        if (image == imagePersonAvatarChoice) {
          return _save(
            id,
            (latest) => withPictures(latest.copyWith(avatar: true)),
          );
        }
        final path = await _storePicture(image);
        if (path == null || !mounted) return;
        _save(
          id,
          (latest) => withPictures(
            latest.copyWith(pictures: [...latest.pictures, path]),
          ),
        );
      },
      onRemovePicture: (path) {
        _save(
          id,
          (latest) => latest.copyWith(
            pictures: [
              for (final it in latest.pictures)
                if (it != path) it,
            ],
          ),
        );
        final file = File(resolveGlazeFilePath(path) ?? path);
        unawaited(file.delete().then((_) {}, onError: (_) {}));
      },
    );
  }

  /// Keeps a picked data URL as a file; its path is relative to the data root.
  Future<String?> _storePicture(String dataUrl) async {
    final comma = dataUrl.indexOf(',');
    if (comma < 0) return null;
    final mime = dataUrl.substring('data:'.length, dataUrl.indexOf(';'));
    final storage = await ref.read(imageStorageProvider.future);
    final path = await storage.saveBytes(
      base64Decode(dataUrl.substring(comma + 1)),
      imagePeopleFolder,
      generateId(),
      mime == 'image/jpeg' ? 'jpg' : mime.split('/').last,
    );
    return relativeGlazeFilePath(path);
  }
}
