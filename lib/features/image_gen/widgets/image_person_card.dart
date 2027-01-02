import 'dart:io';
import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/platform_paths.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/avatar_image.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/glaze_expansion_tile.dart';
import '../../../shared/widgets/glaze_text_field.dart';
import '../../../shared/widgets/menu_group.dart';
import '../image_gen_models.dart';
import 'rows.dart' as rows;

/// An entry of the list of what to send: a text, or none.
typedef _Choice = (ImagePersonMode, ImageLook?);

/// One person of the picture in the image-gen sheet: what of them is sent,
/// their appearance and their pictures. Collapsed it says what will go.
class ImagePersonCard extends StatelessWidget {
  const ImagePersonCard({
    super.key,
    required this.name,
    required this.role,
    required this.savedFor,
    required this.avatarPath,
    required this.person,
    required this.mode,
    required this.takesImages,
    required this.look,
    required this.readsTags,
    required this.noPicturesNote,
    required this.appearance,
    required this.onChanged,
    required this.onLookChanged,
    required this.onAppearanceChanged,
    required this.onTagsChanged,
    required this.onAddPicture,
    required this.onRemovePicture,
    this.initiallyExpanded = false,
  });

  final String name;
  final String role;

  /// Where the settings apply, shown under them.
  final String savedFor;
  final String? avatarPath;
  final ImagePerson person;

  /// What really happens with the current model.
  final ImagePersonMode mode;
  final bool takesImages;

  /// Which text is sent, see `ImageGenPeople.lookOf`.
  final ImageLook look;

  /// Whether the model reads the prompt as tags.
  final bool readsTags;

  /// Why pictures do not go when [takesImages] is false.
  final String noPicturesNote;
  final String appearance;
  final ValueChanged<ImagePerson> onChanged;
  final ValueChanged<ImageLook> onLookChanged;
  final ValueChanged<String> onAppearanceChanged;
  final ValueChanged<String> onTagsChanged;
  final VoidCallback onAddPicture;
  final ValueChanged<String> onRemovePicture;
  final bool initiallyExpanded;

  bool get _hasAvatar => person.avatar && (avatarPath ?? '').isNotEmpty;

  int get _pictureCount => person.pictures.length + (_hasAvatar ? 1 : 0);

  String get _summary {
    final pictures = min(_pictureCount, maxPicturesPerPerson);
    final undescribed = appearance.trim().isEmpty && person.tags.trim().isEmpty;
    final key = switch (mode) {
      ImagePersonMode.off => 'imggen_person_sends_nothing',
      ImagePersonMode.both when pictures > 0 && !undescribed =>
        'imggen_person_sends_both',
      ImagePersonMode.image ||
      ImagePersonMode.both when pictures > 0 => 'imggen_person_sends_pictures',
      _ when undescribed => 'imggen_person_empty',
      _ => 'imggen_person_sends_text',
    };
    return '$role · ${key.tr(args: ['$pictures'])}';
  }

  @override
  Widget build(BuildContext context) {
    final avatar = glazeAvatarImage(avatarPath);
    return GlazeExpansionTile(
      initiallyExpanded: initiallyExpanded,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      leading: CircleAvatar(
        radius: 22,
        backgroundColor: context.cs.primary.withValues(alpha: 0.18),
        backgroundImage: avatar,
        child: avatar == null
            ? Text(name.isEmpty ? '?' : name.characters.first.toUpperCase())
            : null,
      ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(_summary),
      children: [
        MenuSelectorItem(
          label: 'imggen_person_mode'.tr(),
          currentValue: _choiceLabel(_choice),
          onTap: () => _choose(context),
        ),
        if (_choice case (_, final look?))
          _TextField(
            key: ValueKey(look),
            hint: 'imggen_person_${look.name}_hint'.tr(),
            value: _textOf(look),
            note: _textNote(look),
            onChanged: look == ImageLook.tags
                ? onTagsChanged
                : onAppearanceChanged,
          ),
        MenuSubHeader('imggen_refs'.tr()),
        if (!takesImages)
          rows.ImageGenCaption(noPicturesNote)
        else if ((_hasAvatar || person.pictures.isNotEmpty) && mode.sendsText)
          rows.ImageGenCaption(
            (mode == ImagePersonMode.both
                    ? 'imggen_person_pictures_along'
                    : 'imggen_person_pictures_kept')
                .tr(),
          ),
        _pictures(context),
        rows.ImageGenCaption(
          'imggen_person_max_pictures'.tr(args: ['$maxPicturesPerPerson']),
        ),
        rows.ImageGenCaption(savedFor),
      ],
    );
  }

  /// The entry of the list that is picked: a text, or no text at all.
  _Choice get _choice =>
      mode.sendsText ? (ImagePersonMode.both, look) : (mode, null);

  static String _choiceLabel(_Choice choice) => switch (choice) {
    (_, final look?) => 'imggen_person_${look.name}'.tr(),
    (ImagePersonMode.image, _) => 'imggen_person_mode_image'.tr(),
    _ => 'imggen_person_mode_off'.tr(),
  };

  String _textOf(ImageLook look) =>
      look == ImageLook.tags ? person.tags : appearance;

  void _choose(BuildContext context) => GlazeBottomSheet.show<void>(
    context,
    title: 'imggen_person_mode'.tr(),
    items: [
      for (final choice in <_Choice>[
        for (final look in ImageLook.values) (ImagePersonMode.both, look),
        if (takesImages) (ImagePersonMode.image, null),
        (ImagePersonMode.off, null),
      ])
        BottomSheetItem(
          label: _choiceLabel(choice),
          hint: switch (choice.$2) {
            null => null,
            final look => [
              'imggen_person_${look.name}_desc'.tr(),
              if (_textOf(look).trim().isNotEmpty) 'imggen_person_filled'.tr(),
            ].join(' · '),
          },
          icon: choice == _choice ? Icons.check : null,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            if (choice.$2 case final look?) {
              onLookChanged(look);
            } else {
              onChanged(person.copyWith(mode: choice.$1));
            }
          },
        ),
    ],
  );

  /// What becomes of the text in the field.
  String _textNote(ImageLook look) {
    final fits = (look == ImageLook.tags) == readsTags;
    if (_textOf(look).trim().isNotEmpty) {
      return (fits
              ? 'imggen_person_text_sent'
              : 'imggen_person_text_other_${look.name}')
          .tr();
    }
    final other = look == ImageLook.tags ? ImageLook.words : ImageLook.tags;
    return (_textOf(other).trim().isEmpty
            ? 'imggen_person_text_empty'
            : 'imggen_person_text_empty_${other.name}')
        .tr();
  }

  Widget _pictures(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Opacity(
      // Kept, but not sent right now.
      opacity: mode.sendsPictures ? 1 : 0.5,
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          if (_hasAvatar)
            _PictureTile(
              image: glazeAvatarImage(avatarPath),
              label: 'imggen_person_avatar'.tr(),
              onRemove: () => onChanged(person.copyWith(avatar: false)),
            ),
          for (final (i, path) in person.pictures.indexed)
            _PictureTile(
              sent: i + (_hasAvatar ? 1 : 0) < maxPicturesPerPerson,
              image: FileImage(File(resolveGlazeFilePath(path) ?? path)),
              onRemove: () => onRemovePicture(path),
            ),
          if (_pictureCount < maxPicturesPerPerson)
            Semantics(
              button: true,
              label: 'imggen_add_ref'.tr(),
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: onAddPicture,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: _PictureTile.width,
                  height: _PictureTile.height,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.cs.outlineVariant),
                  ),
                  child: Icon(Icons.add, color: context.cs.primary),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PictureTile extends StatelessWidget {
  const _PictureTile({
    required this.image,
    required this.onRemove,
    this.label,
    this.sent = true,
  });

  static const double width = 72;
  static const double height = 92;

  final ImageProvider? image;
  final String? label;
  final VoidCallback onRemove;

  /// False for one past [maxPicturesPerPerson], added before there was a limit.
  final bool sent;

  @override
  Widget build(BuildContext context) {
    const broken = Center(child: Icon(Icons.broken_image_outlined, size: 20));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: context.cs.surfaceContainerHighest),
            if (image case final image?)
              Image(
                image: image,
                fit: BoxFit.cover,
                opacity: sent ? null : const AlwaysStoppedAnimation(0.35),
                errorBuilder: (_, _, _) => broken,
              )
            else
              broken,
            if (label case final label?)
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  color: Colors.black54,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topRight,
              child: IconButton(
                onPressed: onRemove,
                tooltip: 'btn_delete'.tr(),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                icon: const CircleAvatar(
                  radius: 11,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextField extends StatefulWidget {
  const _TextField({
    super.key,
    required this.note,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final String note;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The stored value lags behind the typing; it must not overwrite it.
    if (!_focus.hasFocus && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlazeTextField(
          controller: _controller,
          expandTitle: 'action_edit'.tr(),
          focusNode: _focus,
          minLines: 2,
          maxLines: 8,
          hint: widget.hint,
          onChanged: widget.onChanged,
        ),
        const SizedBox(height: 6),
        Text(
          widget.note,
          style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant),
        ),
      ],
    ),
  );
}
