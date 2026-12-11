import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/folder.dart';
import '../../core/platform/wallpaper.dart';
import '../../core/services/file_export_service.dart';
import '../../core/state/folder_provider.dart';
import '../../shared/shell/desktop/desktop_floating_provider.dart';
import '../../shared/theme/theme_font_provider.dart';
import '../../shared/theme/theme_preset.dart';
import '../../shared/theme/theme_provider.dart';
import '../../shared/widgets/folder_section.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glaze_toast.dart';
import 'theme_editor_screen.dart';
import 'theme_preset_screen.dart';

/// What the theme list does to one theme — apply, edit, rename, clone,
/// export, delete — and how themes get in: made new or imported from a file.
///
/// A theme made or imported while a folder is open is filed into it
/// ([currentThemeFolderId]).
mixin ThemePresetActions on ConsumerState<ThemePresetScreen> {
  /// The folder the list is browsing, or null at the top level.
  String? get currentThemeFolderId;

  Future<void> _fileInCurrentFolder(String themeId) async {
    final folderId = currentThemeFolderId;
    if (folderId == null) return;
    await ref.read(folderRepoProvider).addMember(folderId, themeId);
  }

  void showThemeActions(
    BuildContext context,
    ThemePreset preset,
    bool isActive,
  ) {
    final folderId = currentThemeFolderId;
    GlazeBottomSheet.show<void>(
      context,
      title: preset.name,
      items: [
        BottomSheetItem(
          icon: Icons.tune,
          label: 'theme_edit_theme'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_openThemeEditor(preset, isActive: isActive));
          },
        ),
        BottomSheetItem(
          icon: Icons.drive_file_rename_outline,
          label: 'action_rename'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            _renamePreset(preset);
          },
        ),
        BottomSheetItem(
          icon: Icons.create_new_folder_outlined,
          label: 'action_add_to_folder'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            showAddToFolderSheet(
              context,
              domain: FolderDomain.theme,
              targets: [preset.id],
            );
          },
        ),
        if (folderId != null)
          BottomSheetItem(
            icon: Icons.folder_off_outlined,
            label: 'action_remove_from_folder'.tr(),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              unawaited(
                ref.read(folderRepoProvider).removeMember(folderId, preset.id),
              );
            },
          ),
        if (!preset.isBuiltIn)
          BottomSheetItem(
            icon: Icons.copy_all_outlined,
            label: 'theme_clone_theme'.tr(),
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              unawaited(_clonePreset(preset));
            },
          ),
        BottomSheetItem(
          icon: Icons.upload_file,
          label: 'action_export'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_exportPreset(preset));
          },
        ),
        if (!preset.isBuiltIn)
          BottomSheetItem(
            icon: Icons.delete_outline,
            label: 'btn_delete'.tr(),
            isDestructive: true,
            onTap: () {
              Navigator.of(context, rootNavigator: true).pop();
              unawaited(confirmDeleteThemes([preset.id]));
            },
          ),
      ],
    );
  }

  void showAddThemeSheet(BuildContext context) {
    GlazeBottomSheet.show<void>(
      context,
      title: 'theme_add_theme'.tr(),
      items: [
        BottomSheetItem(
          icon: Icons.add_rounded,
          label: 'theme_new_theme'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_createNewTheme());
          },
        ),
        BottomSheetItem(
          icon: Icons.file_download_outlined,
          label: 'hint_import_file'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            unawaited(_importTheme());
          },
        ),
        BottomSheetItem(
          icon: Icons.create_new_folder_rounded,
          label: 'folder_new'.tr(),
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            showCreateFolderDialog(context, ref, FolderDomain.theme);
          },
        ),
      ],
    );
  }

  void _renamePreset(ThemePreset preset) {
    GlazeBottomSheet.show<void>(
      context,
      title: 'theme_rename_theme'.tr(),
      input: BottomSheetInput(
        placeholder: 'theme_name_placeholder'.tr(),
        value: preset.name,
        confirmLabel: 'action_rename'.tr(),
        onConfirm: (val) async {
          Navigator.of(context, rootNavigator: true).pop();
          if (val.trim().isNotEmpty) {
            final renamed = preset.copyWith(name: val.trim());
            await ref.read(themeProvider.notifier).updatePreset(renamed);
          }
        },
      ),
    );
  }

  Future<void> _clonePreset(ThemePreset preset) async {
    final clone = preset.copyWith(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: '${preset.name} (copy)',
    );
    await ref.read(themeProvider.notifier).importPreset(clone);
    await _fileInCurrentFolder(clone.id);
    await ref.read(themeProvider.notifier).applyPreset(clone);
  }

  Future<void> _exportPreset(ThemePreset preset) async {
    try {
      final json = jsonEncode(preset.toJson());
      final filename =
          '${preset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.json';
      final path = await FileExportService.export(
        data: json,
        filename: filename,
        subfolder: 'themes',
      );
      if (path.isEmpty) return; // user cancelled the save dialog
      if (!mounted) return;
      GlazeToast.show(context, 'Theme exported to $path');
    } catch (e) {
      if (!mounted) return;
      GlazeErrorDialog.show(
        context,
        e,
        prefix: 'error_export_failed_prefix'.tr(),
      );
    }
  }

  Future<void> _openThemeEditor(
    ThemePreset preset, {
    required bool isActive,
  }) async {
    if (!isActive) {
      await ref.read(themeProvider.notifier).applyPreset(preset);
    }
    if (!mounted) return;
    await _pushThemeEditor();
  }

  Future<void> _createNewTheme() async {
    final preset = ThemePreset(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: 'theme_new_theme'.tr(),
    );
    await ref.read(themeProvider.notifier).importPreset(preset);
    await _fileInCurrentFolder(preset.id);
    await ref.read(themeProvider.notifier).applyPreset(preset);
    if (!mounted) return;
    await _pushThemeEditor();
  }

  /// Opens the editor on the active theme: in the desktop window this list
  /// sits in, as every screen reached from the Menu does there, and over the
  /// whole app on phones.
  Future<void> _pushThemeEditor() async {
    if (floatOnDesktop(context, 'theme-editor', push: true)) return;
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const ThemeEditorScreen()));
  }

  Future<void> _importTheme() async {
    try {
      final result = await FilePicker.pickFiles(
        type: Platform.isIOS ? FileType.any : FileType.custom,
        allowedExtensions: Platform.isIOS
            ? null
            : ['json', 'thm', 'zip', 'gtheme'],
        dialogTitle: 'theme_import_theme'.tr(),
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.path == null) return;
      final path = file.path!;
      final lowerPath = path.toLowerCase();
      final isSupported = const [
        '.json',
        '.thm',
        '.zip',
        '.gtheme',
      ].any(lowerPath.endsWith);
      if (!isSupported) {
        if (mounted) {
          GlazeErrorDialog.show(context, 'theme_unsupported_file_type'.tr());
        }
        return;
      }

      final preset = await ref
          .read(themeProvider.notifier)
          .importPresetFromFile(path);
      if (preset == null) return;
      await _fileInCurrentFolder(preset.id);

      if (mounted) {
        GlazeToast.show(
          context,
          'theme_imported_message'.tr(namedArgs: {'name': preset.name}),
        );
      }
    } on FormatException catch (e) {
      if (mounted) {
        GlazeErrorDialog.show(
          context,
          'theme_invalid_theme_file'.tr(namedArgs: {'message': e.message}),
        );
      }
    } catch (e) {
      if (mounted) {
        GlazeErrorDialog.show(
          context,
          e,
          prefix: 'error_import_failed_prefix'.tr(),
        );
      }
    }
  }

  /// Applies a preset from a direct tap. For Material You, also offers the
  /// wallpaper-background permission prompt (Android only).
  Future<void> selectThemePreset(ThemePreset preset) async {
    await ref.read(themeProvider.notifier).applyPreset(preset);
    if (preset.isMaterialYou) {
      await _promptWallpaperPermissionIfNeeded();
    }
  }

  /// Material You uses the device wallpaper as its background, which needs the
  /// storage/media permission. Show a sheet explaining this with grant/decline
  /// options. No-op when not on Android or the permission is already granted.
  Future<void> _promptWallpaperPermissionIfNeeded() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (await Wallpaper.hasPermission()) return;
    if (!mounted) return;
    await GlazeBottomSheet.show<void>(
      context,
      title: 'theme_wallpaper_permission_title'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.wallpaper_outlined,
        description: 'theme_wallpaper_permission_desc'.tr(),
      ),
      items: [
        BottomSheetItem(
          icon: Icons.check_circle_outline,
          label: 'theme_wallpaper_permission_grant'.tr(),
          centered: true,
          onTap: () async {
            Navigator.of(context, rootNavigator: true).pop();
            final granted = await Wallpaper.requestPermission();
            if (granted && mounted) {
              ref.invalidate(wallpaperBytesProvider);
            }
          },
        ),
        BottomSheetItem(
          icon: Icons.close,
          label: 'theme_wallpaper_permission_decline'.tr(),
          isDestructive: true,
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
      ],
    );
  }

  /// Asks, then deletes the themes [ids]. Built-in themes cannot be deleted
  /// and are skipped. Returns whether anything was deleted.
  Future<bool> confirmDeleteThemes(List<String> ids) async {
    final presets = ref.read(themeProvider).presets;
    final deletable = [
      for (final id in ids)
        if (presets.any((p) => p.id == id && !p.isBuiltIn)) id,
    ];
    if (deletable.isEmpty) return false;
    final confirmed = await GlazeBottomSheet.show<bool>(
      context,
      title: 'btn_delete'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.delete_outline,
        description: deletable.length == 1
            ? 'theme_confirm_delete_message'.tr()
            : 'theme_delete_selected_confirm'.tr(args: ['${deletable.length}']),
      ),
      items: [
        BottomSheetItem(
          label: 'btn_delete'.tr(),
          isDestructive: true,
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
        BottomSheetItem(
          label: 'action_cancel'.tr(),
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(false),
        ),
      ],
    );
    if (confirmed != true) return false;
    final notifier = ref.read(themeProvider.notifier);
    final folders = ref.read(folderRepoProvider);
    // One at a time: each delete reloads the stored list.
    for (final id in deletable) {
      await notifier.deletePreset(id);
      await folders.deleteMembersForMember(FolderDomain.theme, id);
    }
    return true;
  }
}
