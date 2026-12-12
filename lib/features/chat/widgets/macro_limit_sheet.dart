import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/models/chat_message.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';

/// The macros of [message]'s visible variation that hit a `MacroLimits` cap
/// while its prompt was built (`swipesMeta[…]['macroLimitHits']`).
List<String> macroLimitHitsOf(ChatMessage message) {
  final meta = message.swipesMeta;
  if (message.swipeId < 0 || message.swipeId >= meta.length) return const [];
  final hits = meta[message.swipeId]['macroLimitHits'];
  return hits is List ? hits.whereType<String>().toList() : const [];
}

/// Explains the "Macro limit reached" chip under a reply: a macro in its
/// prompt asked for more than Glaze allows and was clamped or left out.
Future<void> showMacroLimitSheet(BuildContext context, List<String> macros) {
  final names = macros.map((m) => '{{$m}}').join(', ');
  return GlazeBottomSheet.show<void>(
    context,
    title: 'macro_limit_title'.tr(),
    bigInfo: BottomSheetBigInfo(
      icon: Icons.warning_amber_rounded,
      description: names.isEmpty
          ? 'macro_limit_desc'.tr()
          : '${'macro_limit_desc'.tr()}\n\n'
                '${'macro_limit_which'.tr(namedArgs: {'macros': names})}',
    ),
  );
}
