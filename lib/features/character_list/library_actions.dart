import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

import '../../core/services/character_bulk_import_service.dart';
import '../../core/services/character_export_helper.dart';
import '../../core/state/character_folder_provider.dart';
import '../../core/state/character_provider.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_sheet.dart';
import '../../shared/widgets/glaze_toast.dart';
import '../catalog/widgets/widgets.dart';
import 'character_detail_screen.dart';
import 'character_import_persistence_provider.dart';
import 'character_editor_screen.dart';
import 'character_selection_provider.dart';
import 'widgets/character_variations_sheet.dart';
import 'widgets/import_progress_dialog.dart';
import 'widgets/widgets.dart';

// What the library does to characters and folders, apart from the screen
// that offers it: the Characters screen and a theme's own library
// (theme_widget_actions.dart) both call these.

/// Opens [characterId] as the library does: a variation group asks which
/// variation first, a single character opens its page.
Future<void> openLibraryCharacter(
  BuildContext context,
  WidgetRef ref,
  String characterId,
) async {
  final character = ref.read(characterByIdProvider(characterId));
  if (character == null) return;
  final groupId = character.variantGroupId.isEmpty
      ? character.id
      : character.variantGroupId;
  final count = ref.read(variantGroupStatsProvider).value?[groupId]?.count ?? 1;
  if (count > 1) {
    showCharacterVariationsSheet(
      context,
      groupId: groupId,
      sourceId: character.id,
    );
    return;
  }
  final result = await showGlazeSheet<String>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => CharacterDetailScreen(charId: character.id),
  );
  if (result != null && result.isNotEmpty && context.mounted) {
    context.go(result);
  }
}

/// Turns favorite on for every one of [ids] when any is off, else off for
/// all.
Future<void> toggleCharactersFavorite(WidgetRef ref, Set<String> ids) async {
  final all = ref.read(charactersProvider).value ?? const [];
  final chosen = all.where((c) => ids.contains(c.id)).toList();
  if (chosen.isEmpty) return;
  final fav = chosen.any((c) => !c.fav);
  final notifier = ref.read(charactersProvider.notifier);
  for (final c in chosen) {
    if (c.fav != fav) await notifier.save(c.copyWith(fav: fav));
  }
}

/// Takes [ids] out of folder [folderId].
Future<void> removeCharactersFromFolder(
  WidgetRef ref,
  String folderId,
  Set<String> ids,
) async {
  final repo = ref.read(characterFolderRepoProvider);
  for (final id in ids) {
    await repo.removeMember(folderId, id);
  }
}

void promptRenameCharacterFolder(
  BuildContext context,
  WidgetRef ref,
  String folderId,
  String name,
) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'folder_rename_title'.tr(),
    child: FolderNameDialog(
      initialName: name,
      confirmLabel: 'btn_save'.tr(),
      onSubmit: (name) =>
          ref.read(characterFolderRepoProvider).rename(folderId, name),
    ),
  );
}

void confirmDeleteCharacterFolder(
  BuildContext context,
  WidgetRef ref,
  String folderId,
) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'folder_delete_title'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.delete_outline,
      description: 'folder_delete_confirm'.tr(),
    ),
    items: [
      BottomSheetItem(
        label: 'btn_delete'.tr(),
        isDestructive: true,
        centered: true,
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          ref.read(characterFolderRepoProvider).delete(folderId);
        },
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

Future<void> showAddCharacterSheet(BuildContext context, WidgetRef ref) async {
  await GlazeBottomSheet.show<void>(
    context,
    title: 'Add Character',
    items: [
      BottomSheetItem(
        icon: Icons.add_rounded,
        label: 'action_create_new'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          openCharacterCreator(context);
        },
      ),
      BottomSheetItem(
        icon: Icons.file_open_outlined,
        label: 'action_import'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          importCharacterFiles(context, ref);
        },
      ),
      BottomSheetItem(
        icon: Icons.link_rounded,
        label: 'action_import_janitor'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          GlazeBottomSheet.show<void>(
            context,
            title: 'action_import_janitor'.tr(),
            child: const ImportUrlDialog(),
          );
        },
      ),
      BottomSheetItem(
        icon: Icons.create_new_folder_rounded,
        label: 'folder_new'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          promptCreateCharacterFolder(context, ref);
        },
      ),
    ],
  );
}

void promptCreateCharacterFolder(BuildContext context, WidgetRef ref) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'folder_create_title'.tr(),
    child: FolderNameDialog(
      confirmLabel: 'btn_create'.tr(),
      onSubmit: (name) =>
          ref.read(characterFolderRepoProvider).create(name: name),
    ),
  );
}

// ── Multi-select bulk actions ────────────────────────────────────────────

void showCharacterSelectionActions(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) {
  GlazeBottomSheet.show<void>(
    context,
    title: '${ids.length} ${'selected_count'.tr()}',
    items: [
      BottomSheetItem(
        icon: Icons.share_rounded,
        label: 'action_export'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          showCharacterExportFormats(context, ref, ids);
        },
      ),
      BottomSheetItem(
        icon: Icons.favorite,
        label: 'action_add_fav'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          addCharactersToFavorites(context, ref, ids);
        },
      ),
      BottomSheetItem(
        icon: Icons.create_new_folder_outlined,
        label: 'action_add_to_folder'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          showAddCharactersToFolder(context, ref, ids);
        },
      ),
      BottomSheetItem(
        icon: Icons.visibility_off_outlined,
        label: 'action_hide'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          hideCharacters(context, ref, ids);
        },
      ),
      BottomSheetItem(
        icon: Icons.delete_rounded,
        label: 'action_delete'.tr(),
        isDestructive: true,
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          confirmDeleteCharacters(context, ref, ids);
        },
      ),
    ],
  );
}

void showCharacterExportFormats(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) {
  GlazeBottomSheet.show<void>(
    context,
    title: 'action_export'.tr(),
    items: [
      BottomSheetItem(
        icon: Icons.image_outlined,
        label: 'label_export_png'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          _runMassExport(context, ref, ids, 'png');
        },
      ),
      BottomSheetItem(
        icon: Icons.code_rounded,
        label: 'label_export_json'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          _runMassExport(context, ref, ids, 'json');
        },
      ),
      BottomSheetItem(
        icon: Icons.folder_zip_rounded,
        label: 'label_export_zip'.tr(),
        onTap: () {
          Navigator.of(context, rootNavigator: true).pop();
          _runMassExport(context, ref, ids, 'zip');
        },
      ),
    ],
  );
}

Future<void> _runMassExport(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
  String format,
) async {
  final all = ref.read(charactersProvider).value ?? const [];
  final chars = all.where((c) => ids.contains(c.id)).toList();
  int exported = 0;
  String? lastError;
  for (final c in chars) {
    try {
      final path = await exportCharacterToFile(
        ref: ref,
        character: c,
        format: format,
      );
      // Empty path = the user cancelled the save dialog — stop the loop
      // instead of counting the file as exported (or re-prompting).
      if (path.isEmpty) break;
      exported++;
    } catch (e) {
      lastError = '$e';
    }
  }
  if (!context.mounted) return;
  ref.read(characterSelectionProvider.notifier).clear();
  if (exported > 0) {
    GlazeToast.show(
      context,
      'Exported $exported ${'count_characters'.plural(exported)}',
    );
  } else if (lastError != null) {
    GlazeToast.show(context, lastError);
  }
}

Future<void> addCharactersToFavorites(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) async {
  final all = ref.read(charactersProvider).value ?? const [];
  final notifier = ref.read(charactersProvider.notifier);
  for (final c in all.where((c) => ids.contains(c.id))) {
    if (!c.fav) await notifier.save(c.copyWith(fav: true));
  }
  if (!context.mounted) return;
  ref.read(characterSelectionProvider.notifier).clear();
  GlazeToast.show(context, 'action_add_fav'.tr());
}

Future<void> hideCharacters(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) async {
  // Batched: all hidden in one transaction → the grid rebuilds once and the
  // cards leave together instead of blinking out one-by-one.
  await ref.read(charactersProvider.notifier).setHiddenMany(ids, true);
  if (!context.mounted) return;
  ref.read(characterSelectionProvider.notifier).clear();
  GlazeToast.show(context, 'chars_hidden_toast'.plural(ids.length));
  if (ids.isNotEmpty) {
    await maybeShowCharacterHidingOnboarding(context);
  }
}

void showAddCharactersToFolder(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) {
  showGlazeSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AddCharactersToFolderSheet(
      characterIds: ids,
      onDone: () => ref.read(characterSelectionProvider.notifier).clear(),
    ),
  );
}

void confirmDeleteCharacters(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
) {
  final count = ids.length;
  GlazeBottomSheet.show<void>(
    context,
    title: 'action_delete'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.delete_outline,
      description:
          'Delete $count ${'count_characters'.plural(count)}? This cannot be undone.',
    ),
    items: [
      BottomSheetItem(
        label: 'btn_delete'.tr(),
        isDestructive: true,
        centered: true,
        onTap: () async {
          Navigator.of(context, rootNavigator: true).pop();
          final notifier = ref.read(charactersProvider.notifier);
          // Crumble every selected card to dust simultaneously, then batch the
          // actual deletion so the rows leave the grid in one frame (not one
          // slow row at a time).
          ref.read(characterDisintegrationProvider.notifier).mark(ids);
          // Fold the selection bar away while the cards dissolve.
          ref.read(characterSelectionProvider.notifier).clear();
          // Let the dust sweep run (matches the card's dust controller).
          await Future<void>.delayed(const Duration(milliseconds: 900));
          await notifier.removeMany(ids);
          ref.read(characterDisintegrationProvider.notifier).clear();
        },
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

Future<void> importCharacterFiles(BuildContext context, WidgetRef ref) async {
  try {
    if (Platform.isIOS) {
      final source = await GlazeBottomSheet.show<_ImportSource>(
        context,
        title: 'onboarding_action_import'.tr(),
        items: [
          BottomSheetItem(
            icon: Icons.photo_library,
            label: 'From Gallery',
            onTap: () => Navigator.of(
              context,
              rootNavigator: true,
            ).pop(_ImportSource.gallery),
          ),
          BottomSheetItem(
            icon: Icons.folder_open,
            label: 'From Files',
            onTap: () => Navigator.of(
              context,
              rootNavigator: true,
            ).pop(_ImportSource.files),
          ),
        ],
      );
      if (source == null) return;
      if (!context.mounted) return;
      if (source == _ImportSource.gallery) {
        await _importFromGallery(context, ref);
      } else {
        await _importFromFiles(context, ref);
      }
    } else {
      await _importFromFiles(context, ref);
    }
  } catch (e) {
    if (!context.mounted) return;
    GlazeErrorDialog.show(
      context,
      e,
      prefix: 'error_import_failed_prefix'.tr(),
    );
  }
}

Future<void> _importFromGallery(BuildContext context, WidgetRef ref) async {
  // photo_manager exposes the ORIGINAL asset bytes (via PhotoKit on iOS).
  // image_picker re-encodes the picked photo through UIImage, which strips
  // the PNG tEXt chunks that hold the character-card JSON — so a card picked
  // from the gallery would import as a plain image. Reading originBytes keeps
  // the chunks intact while still presenting a native gallery grid.
  final permission = await PhotoManager.requestPermissionExtend();
  if (!permission.hasAccess) {
    if (!context.mounted) return;
    GlazeToast.show(
      context,
      'Photo access denied. Enable it in Settings to import from gallery.',
    );
    return;
  }
  if (!context.mounted) return;

  final assets = await AssetPicker.pickAssets(
    context,
    pickerConfig: const AssetPickerConfig(
      requestType: RequestType.image,
      maxAssets: 50,
    ),
  );
  if (!context.mounted) return;
  if (assets == null || assets.isEmpty) return;

  // Names are resolved up front (a cheap metadata read); the pixels of each
  // asset are only fetched when its turn comes, one asset at a time.
  final sources = <CharacterImportSource>[];
  for (final asset in assets) {
    var name = await asset.titleAsync;
    if (name.isEmpty) name = '${asset.id}.png';
    sources.add(
      CharacterImportSource(
        name: name,
        openBytes: () async {
          final bytes = await _loadOriginalBytes(asset);
          if (bytes == null) {
            throw StateError(
              'could not load the original (not downloaded from iCloud?)',
            );
          }
          return bytes;
        },
      ),
    );
  }

  if (!context.mounted) return;
  await runCharacterBulkImport(context, ref, sources);
}

/// Reads the untouched original bytes of a gallery [asset] so embedded PNG
/// tEXt chunks survive. Falls back to the origin file, and returns null when
/// the asset can't be materialised (e.g. an iCloud photo not yet downloaded).
Future<Uint8List?> _loadOriginalBytes(AssetEntity asset) async {
  final origin = await asset.originBytes;
  if (origin != null) return origin;
  final file = await asset.originFile;
  return file?.readAsBytes();
}

Future<void> _importFromFiles(BuildContext context, WidgetRef ref) async {
  final result = await FilePicker.pickFiles(
    type: Platform.isIOS ? FileType.any : FileType.custom,
    allowedExtensions: Platform.isIOS ? null : ['png', 'json', 'charx', 'zip'],
    allowMultiple: true,
    // Deliberately NOT `withData: true`: the picker would load every selected
    // file into memory before returning, and a few hundred cards blow the
    // heap before a single one is parsed. The runner reads them one at a time
    // from disk instead (bytes remain the fallback for a pathless pick).
    withData: false,
  );
  if (!context.mounted) return;
  if (result == null || result.files.isEmpty) return;

  final sources = <CharacterImportSource>[];
  for (final file in result.files) {
    final path = file.path;
    final bytes = file.bytes;
    if (path != null && path.isNotEmpty) {
      sources.add(CharacterImportSource(name: file.name, path: path));
    } else if (bytes != null) {
      sources.add(
        CharacterImportSource(name: file.name, openBytes: () async => bytes),
      );
    }
  }
  if (sources.isEmpty) return;

  await runCharacterBulkImport(context, ref, sources);
}

/// Runs a mass import serially behind a progress dialog.
///
/// One card at a time: read, parse, persist, release — the runner yields to
/// the event loop between cards, so the dialog keeps repainting and Cancel
/// keeps responding no matter how many files were picked.
Future<void> runCharacterBulkImport(
  BuildContext context,
  WidgetRef ref,
  List<CharacterImportSource> sources,
) async {
  if (sources.isEmpty) return;

  final service = await ref.read(characterBulkImportServiceFactoryProvider)();
  if (!context.mounted) return;

  final progress = ValueNotifier<CharacterBulkImportProgress>(
    CharacterBulkImportProgress(
      completed: 0,
      total: sources.length,
      imported: 0,
      failed: 0,
      currentName: sources.first.name,
    ),
  );
  var cancelled = false;
  var dialogOpen = false;
  var dialogClosed = false;
  final navigator = Navigator.of(context, rootNavigator: true);

  // A couple of cards import faster than a dialog can animate in; only put one
  // up for runs long enough to be worth showing.
  if (sources.length > 1) {
    dialogOpen = true;
    unawaited(
      showImportProgressDialog(
        context,
        progress: progress,
        onCancel: () => cancelled = true,
      ).whenComplete(() => dialogClosed = true),
    );
  }

  CharacterBulkImportReport report;
  try {
    report = await service.run(
      sources,
      onProgress: (value) => progress.value = value,
      isCancelled: () => cancelled,
    );
  } finally {
    // Guarded: popping a dialog that is already gone would take the screen
    // underneath it with it.
    if (dialogOpen && !dialogClosed) navigator.pop();
    // The dialog is still animating out with a listener attached, so let it
    // finish before the notifier goes away.
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 400), progress.dispose),
    );
  }

  if (!context.mounted) return;
  if (report.imported > 0) {
    final summary = StringBuffer(
      '${'import_success'.tr()}: ${report.imported} '
      '${'count_characters'.plural(report.imported)}',
    );
    if (report.failed > 0) {
      final failed = 'import_failed_count'.tr(args: ['${report.failed}']);
      summary.write(' — $failed');
    }
    if (report.cancelled) summary.write(' (${'import_cancelled'.tr()})');
    GlazeToast.show(context, summary.toString());
  } else if (report.cancelled) {
    GlazeToast.show(context, 'import_cancelled'.tr());
  } else if (report.lastError != null) {
    GlazeToast.show(context, report.lastError!);
  }
}

enum _ImportSource { gallery, files }
