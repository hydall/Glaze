import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/llm/vector_rebuild_service.dart';
import '../../../core/state/vector_rebuild_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_action_button.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/menu_group.dart';
import 'vector_rebuild_group.dart';
import 'vector_rebuild_options.dart';

/// Which sources a rebuild covers, how fast it goes, and the full reindex.
/// Advanced: the button in [VectorRebuildGroup] works without touching these.
class VectorRebuildOptionsGroup extends ConsumerStatefulWidget {
  const VectorRebuildOptionsGroup({super.key});

  @override
  ConsumerState<VectorRebuildOptionsGroup> createState() =>
      _VectorRebuildOptionsGroupState();
}

class _VectorRebuildOptionsGroupState
    extends ConsumerState<VectorRebuildOptionsGroup> {
  static const _defaults = VectorRebuildOptions();

  late final TextEditingController _vectorsPerMinuteCtrl;
  late final TextEditingController _batchSizeCtrl;

  @override
  void initState() {
    super.initState();
    final options = ref.read(vectorRebuildOptionsProvider);
    _vectorsPerMinuteCtrl = TextEditingController(
      text: '${options.vectorsPerMinute}',
    );
    _batchSizeCtrl = TextEditingController(text: '${options.batchSize}');
  }

  @override
  void dispose() {
    _vectorsPerMinuteCtrl.dispose();
    _batchSizeCtrl.dispose();
    super.dispose();
  }

  Future<void> _reindex() async {
    if (!await _confirmReindex() || !mounted) return;
    await startVectorRebuild(context, ref, clearExisting: true);
  }

  Future<bool> _confirmReindex() async {
    final confirmed = await GlazeBottomSheet.show<bool>(
      context,
      title: 'vector_reindex_start'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.delete_sweep_outlined,
        description: 'vector_reindex_confirm'.tr(),
      ),
      items: [
        BottomSheetItem(
          label: 'vector_reindex_start'.tr(),
          isDestructive: true,
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
        BottomSheetItem(
          label: 'btn_cancel'.tr(),
          centered: true,
          onTap: () => Navigator.of(context, rootNavigator: true).pop(false),
        ),
      ],
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(vectorRebuildOptionsProvider);
    final notifier = ref.read(vectorRebuildOptionsProvider.notifier);
    final state = ref.watch(vectorRebuildControllerProvider);
    // Settings are locked while a run uses them.
    final locked = state.isRunning || state.isPaused;

    MenuSwitchItem source(VectorRebuildSource source, String label) =>
        MenuSwitchItem(
          label: label,
          value: options.sources.contains(source),
          onChanged: (v) {
            if (!locked) notifier.setSource(source, v);
          },
        );

    return MenuGroup(
      header: 'vector_rebuild_title'.tr(),
      items: [
        source(
          VectorRebuildSource.memoryBooks,
          'vector_rebuild_memory_books'.tr(),
        ),
        source(VectorRebuildSource.lorebooks, 'vector_rebuild_lorebooks'.tr()),
        source(VectorRebuildSource.rawChat, 'vector_rebuild_raw_chat'.tr()),
        MenuSwitchItem(
          label: 'vector_rebuild_force'.tr(),
          description: 'vector_rebuild_force_desc'.tr(),
          value: options.force,
          onChanged: (v) {
            if (!locked) notifier.update(options.copyWith(force: v));
          },
        ),
        _NumberField(
          label: 'vector_rebuild_per_minute'.tr(),
          controller: _vectorsPerMinuteCtrl,
          placeholder: '${_defaults.vectorsPerMinute}',
          onChanged: (v) => notifier.update(
            options.copyWith(
              vectorsPerMinute: int.tryParse(v) ?? _defaults.vectorsPerMinute,
            ),
          ),
        ),
        _NumberField(
          label: 'vector_rebuild_batch_size'.tr(),
          controller: _batchSizeCtrl,
          placeholder: '${_defaults.batchSize}',
          onChanged: (v) => notifier.update(
            options.copyWith(batchSize: int.tryParse(v) ?? _defaults.batchSize),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlazeActionButton(
                icon: Icons.delete_sweep_outlined,
                label: 'vector_reindex_start'.tr(),
                tone: GlazeActionTone.neutral,
                expand: true,
                onTap: locked ? null : _reindex,
              ),
              const SizedBox(height: 6),
              Text(
                'vector_reindex_desc'.tr(),
                style: TextStyle(
                  fontSize: 12,
                  color: context.cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NumberField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String> onChanged;

  const _NumberField({
    required this.label,
    required this.controller,
    required this.placeholder,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MenuFieldItem(
      label: label,
      controller: controller,
      placeholder: placeholder,
      onChanged: onChanged,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    );
  }
}
