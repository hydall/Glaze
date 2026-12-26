import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../shared/widgets/glaze_bottom_sheet.dart';

bool _asking = false;

/// Asks whether to open [url], which a message's own code wants opened. The
/// code decides where a tap leads, so the reader sees the whole address first.
/// While one question is up, others are dropped.
Future<bool> confirmScriptLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (_asking || uri == null || !context.mounted) return false;
  if (uri.scheme != 'https' && uri.scheme != 'http') return false;
  _asking = true;
  try {
    void answer(bool open) =>
        Navigator.of(context, rootNavigator: true).pop(open);
    final open = await GlazeBottomSheet.show<bool>(
      context,
      title: 'script_link_title'.tr(),
      bigInfo: BottomSheetBigInfo(
        icon: Icons.open_in_new_rounded,
        description: url,
      ),
      items: [
        BottomSheetItem(
          label: 'script_link_open'.tr(),
          centered: true,
          onTap: () => answer(true),
        ),
        BottomSheetItem(
          label: 'btn_cancel'.tr(),
          centered: true,
          onTap: () => answer(false),
        ),
      ],
    );
    return open ?? false;
  } finally {
    _asking = false;
  }
}
