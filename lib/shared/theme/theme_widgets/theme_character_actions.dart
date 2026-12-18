import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_provider.dart';
import '../../../core/utils/platform_paths.dart';
import '../../../features/character_gallery/gallery_provider.dart';
import '../../../features/character_gallery/widgets/character_gallery_view.dart';
import '../../../features/chat/widgets/session_actions.dart';
import '../../../features/chat_history/chat_history_provider.dart';
import '../../widgets/glaze_sheet.dart';
import '../../widgets/image_viewer.dart';
import '../../widgets/sheet_view.dart';
import 'theme_history_actions.dart';

/// What a theme's widget can ask of one character, by event name
/// (ThemeWidgetActions hands over what it does not know):
///
/// - `viewCharacterArt {id}`: the art full screen.
/// - `setGroupFavorite {id, value}`: marks the character's variation group
///   a favorite, or not.
/// - `openGallery {id}`: all of the character's images, with importing, in
///   a sheet. `viewImage {id, index}`: one of them full screen.
///   `addImage {id}`: picks an image and adds it.
/// - `sessionActions {characterId, sessionId}`: export, rename or delete a
///   chat.
///
/// What it does not know goes on to ThemeHistoryActions.
class ThemeCharacterActions {
  ThemeCharacterActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  /// Runs [name]; false when it is not one of these.
  bool handle(String name, DynamicMap args) {
    switch (name) {
      case 'viewCharacterArt':
        _viewArt(args['id']);
      case 'setGroupFavorite':
        final id = _character(args['id']);
        final value = args['value'];
        if (id != null && value is bool) {
          ref.read(charactersProvider.notifier).setGroupFav(id, value);
        }
      case 'openGallery':
        final id = _character(args['id']);
        if (id != null) _openGallery(id);
      case 'viewImage':
        final id = _character(args['id']);
        final index = args['index'];
        final images = id == null ? null : ref.read(galleryProvider(id)).value;
        if (images == null || index is! int) return true;
        if (index < 0 || index >= images.length) return true;
        openCharacterGalleryViewer(
          context,
          ref,
          charId: id!,
          entries: images,
          initialIndex: index,
        );
      case 'addImage':
        final id = _character(args['id']);
        if (id != null) addCharacterGalleryImage(context, ref, id);
      case 'sessionActions':
        final id = _character(args['characterId']);
        final sessionId = args['sessionId'];
        if (id == null || sessionId is! String) return true;
        final session = ref
            .read(characterSessionInfosProvider(id))
            .where((s) => s.sessionId == sessionId)
            .firstOrNull;
        if (session == null) return true;
        showChatSessionActions(context, ref, charId: id, session: session);
      default:
        return ThemeHistoryActions(context, ref).handle(name, args);
    }
    return true;
  }

  /// [raw] when it names one of the user's characters.
  String? _character(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return ref.read(characterByIdProvider(raw))?.id;
  }

  void _viewArt(Object? raw) {
    final id = _character(raw);
    final c = id == null ? null : ref.read(characterByIdProvider(id));
    final path = resolveGlazeFilePath(c?.avatarPath);
    if (c == null || path == null || path.isEmpty) return;
    final display = c.displayName?.trim();
    ImageViewer.show(
      context,
      imageProvider: FileImage(File(path)),
      description: display != null && display.isNotEmpty ? display : c.name,
    );
  }

  void _openGallery(String id) {
    showGlazeSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SheetView(
        title: 'section_images'.tr(),
        showBack: true,
        bodyPadding: EdgeInsets.zero,
        body: Builder(
          builder: (context) => Padding(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
            child: CharacterGalleryView(charId: id),
          ),
        ),
      ),
    );
  }
}
