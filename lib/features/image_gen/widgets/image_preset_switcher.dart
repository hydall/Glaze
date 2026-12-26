import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../shared/state/preset_sort.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/preset_switcher.dart';
import '../../settings/api_preset_selection_provider.dart';
import '../image_gen_models.dart';
import '../image_gen_presets.dart';
import '../image_gen_provider.dart';
import '../image_gen_services.dart';

final imagePresetSortProvider =
    AsyncNotifierProvider<PresetSortNotifier, PresetSortState>(
      () => PresetSortNotifier(
        modeKey: 'imagePresetListSortMode',
        orderKey: 'imagePresetListManualOrder',
      ),
    );

final imagePresetReorderArmedProvider = StateProvider<bool>((ref) => false);

/// Same multi-select as the API configs sheet, with a state of its own.
final imagePresetSelectionProvider =
    NotifierProvider<ApiPresetSelectionNotifier, ApiPresetSelectionState>(
      ApiPresetSelectionNotifier.new,
    );

/// The name of [preset], or the service it draws with while it has none.
String imagePresetLabel(ImageGenSettings settings, ImageGenPreset preset) =>
    preset.name.trim().isNotEmpty
    ? preset.name.trim()
    : _serviceLabel(settings.presetSettings(preset));

String _serviceLabel(ImageGenSettings settings) =>
    ImageGenServices.serviceLabel(
      settings.serviceId,
      'provider_custom'.tr(),
    ) ??
    'unnamed_entry'.tr();

/// The sheet behind the preset pill of the image settings. [onChange] gets an
/// edit to run on the settings as they are at that moment.
Future<void> showImagePresetSwitcher(
  BuildContext context,
  WidgetRef ref, {
  required void Function(ImageGenSettings Function(ImageGenSettings)) onChange,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await PresetSwitcher.show(
    context,
    title: 'imggen_presets_title'.tr(),
    sort: PresetSwitcherSort(
      sort: imagePresetSortProvider,
      reorderArmed: imagePresetReorderArmedProvider,
    ),
    addAction: PresetSwitcherAction(
      icon: Icons.add_circle_outline_rounded,
      label: 'imggen_preset_new'.tr(),
      closesSwitcher: true,
      onTap: () => _createPreset(context, onChange),
    ),
    selection: PresetSwitcherSelection(
      isActive: (ref) => ref.watch(imagePresetSelectionProvider).active,
      header: (context, ref) => _SelectionActions(onChange: onChange),
    ),
    entriesBuilder: (_, sheetRef) {
      final settings = sheetRef
          .watch(imageGenSettingsProvider)
          .value
          ?.withPresets;
      if (settings == null) return const [];
      final selection = sheetRef.watch(imagePresetSelectionProvider);
      final reordering =
          sheetRef.watch(imagePresetSortProvider).value?.mode ==
              PresetSortMode.manual &&
          sheetRef.watch(imagePresetReorderArmedProvider);
      return [
        for (final preset in settings.presets)
          _entry(
            sheetRef,
            settings,
            preset,
            selection: selection,
            reordering: reordering,
            onChange: onChange,
          ),
      ];
    },
  );
  // The selection belongs to the open sheet, not to the one behind it.
  container.read(imagePresetSelectionProvider.notifier).clear();
}

PresetSwitcherEntry _entry(
  WidgetRef ref,
  ImageGenSettings settings,
  ImageGenPreset preset, {
  required ApiPresetSelectionState selection,
  required bool reordering,
  required void Function(ImageGenSettings Function(ImageGenSettings)) onChange,
}) {
  final isSelected = selection.contains(preset.id);
  final notifier = ref.read(imagePresetSelectionProvider.notifier);
  return PresetSwitcherEntry(
    id: preset.id,
    label: imagePresetLabel(settings, preset),
    sublabel: preset.name.trim().isEmpty
        ? null
        : _serviceLabel(settings.presetSettings(preset)),
    createdAt: int.tryParse(preset.id) ?? 0,
    isActive: selection.active
        ? isSelected
        : preset.id == settings.activePresetId,
    isSelected: isSelected,
    icon: selection.active
        ? (isSelected
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded)
        : null,
    closeOnTap: !selection.active,
    // While dragging is armed a long press lifts the row instead.
    onLongPress: reordering ? null : () => notifier.start(preset.id),
    menu: [
      if (settings.presets.length > 1 && !selection.active)
        PresetSwitcherAction(
          icon: Icons.delete_outline_rounded,
          label: 'action_delete'.tr(),
          isDestructive: true,
          onTap: () => onChange((s) => s.withoutPresets({preset.id})),
        ),
    ],
    onSelect: () => selection.active
        ? notifier.toggle(preset.id)
        : onChange((s) => s.withPreset(preset.id)),
  );
}

Future<void> _createPreset(
  BuildContext context,
  void Function(ImageGenSettings Function(ImageGenSettings)) onChange,
) => GlazeBottomSheet.show<void>(
  context,
  title: 'imggen_preset_new'.tr(),
  input: BottomSheetInput(
    placeholder: 'My OpenAI',
    confirmLabel: 'btn_create'.tr(),
    onConfirm: (name) {
      Navigator.of(context, rootNavigator: true).pop();
      final trimmed = name.trim();
      if (trimmed.isEmpty) return;
      final id = DateTime.now().millisecondsSinceEpoch.toString();
      onChange((s) => s.withNewPreset(id: id, name: trimmed));
    },
  ),
);

/// The count and the bulk delete, in the sheet's header while selecting.
class _SelectionActions extends ConsumerWidget {
  const _SelectionActions({required this.onChange});

  final void Function(ImageGenSettings Function(ImageGenSettings)) onChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(imagePresetSelectionProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${selection.count} ${'selected_count'.tr()}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: context.cs.onSurfaceVariant,
          ),
        ),
        IconButton(
          icon: Icon(Icons.delete_outline_rounded, color: context.cs.error),
          tooltip: 'action_delete'.tr(),
          onPressed: () => _confirmDelete(context, ref, selection.ids),
        ),
        IconButton(
          icon: Icon(Icons.close_rounded, color: context.cs.onSurfaceVariant),
          tooltip: 'btn_cancel'.tr(),
          onPressed: () =>
              ref.read(imagePresetSelectionProvider.notifier).clear(),
        ),
      ],
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, Set<String> ids) {
    if (ids.isEmpty) return;
    GlazeBottomSheet.show<void>(
      context,
      title: 'action_delete'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.delete_outline,
        description: 'api_delete_many_confirm'.plural(ids.length),
      ),
      items: [
        BottomSheetItem(
          label: 'btn_delete'.tr(),
          isDestructive: true,
          centered: true,
          onTap: () {
            Navigator.of(context, rootNavigator: true).pop();
            ref.read(imagePresetSelectionProvider.notifier).clear();
            onChange((s) => s.withoutPresets(ids));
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
}
