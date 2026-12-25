import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/lorebook.dart';
import '../../../core/state/lorebook_provider.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../lorebooks/widgets/lorebook_search_type.dart';
import 'vector_rebuild_options.dart';

/// Asks before the Advanced section of the Embeddings screen is reset.
Future<bool> confirmEmbeddingDefaults(BuildContext context) async {
  void close(bool result) =>
      Navigator.of(context, rootNavigator: true).pop(result);
  final confirmed = await GlazeBottomSheet.show<bool>(
    context,
    title: 'action_reset'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.restart_alt_rounded,
      description: 'embeddings_advanced_reset_confirm'.tr(),
    ),
    items: [
      BottomSheetItem(
        label: 'btn_reset'.tr(),
        isDestructive: true,
        centered: true,
        onTap: () => close(true),
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        centered: true,
        onTap: () => close(false),
      ),
    ],
  );
  return confirmed == true;
}

/// Puts the vector search limits and the rebuild options back to their
/// defaults. Search type and both scan depths are everyday settings and stay.
void resetAdvancedVectorSettings(WidgetRef ref) {
  const defaults = LorebookGlobalSettings();
  updateLorebookSettings(
    ref,
    ref
        .read(lorebookSettingsProvider)
        .copyWith(
          vectorThreshold: defaults.vectorThreshold,
          vectorTopK: defaults.vectorTopK,
        ),
  );
  ref
      .read(vectorRebuildOptionsProvider.notifier)
      .update(const VectorRebuildOptions());
}
