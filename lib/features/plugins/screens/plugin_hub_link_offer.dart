import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../compat/tavo/tavo_hub.dart';
import '../models/installed_plugin.dart';
import '../providers/plugin_hub_provider.dart';
import '../providers/plugin_library_provider.dart';

/// The hub plugin [installed] can be linked to: the one [found] holds under
/// its id, by the same author. Null when [installed] already follows the hub,
/// the hub does not know the id, or the hub's plugin is someone else's — a
/// package that only shares an id is not offered that plugin's updates.
@visibleForTesting
TavoHubPlugin? hubPluginToLink(
  InstalledPlugin installed,
  Map<String, TavoHubPlugin> found,
) {
  if (installed.hubSlug != null) return null;
  final hub = found[installed.id];
  if (hub == null || hub.packageId != installed.id || hub.slug.isEmpty) {
    return null;
  }
  String norm(String? a) => (a ?? '').trim().toLowerCase();
  final author = norm(installed.manifest.author);
  if (author.isEmpty || author != norm(hub.author)) return null;
  return hub;
}

/// After a plugin is imported from a file, asks whether to follow it on the
/// hub when the hub has it. Only plugins installed from the hub are checked
/// for updates, so one first tried out from a file never heard of its new
/// versions. A yes marks it the way a hub install does. An unreachable hub
/// asks nothing.
Future<void> offerHubUpdates(
  BuildContext context,
  WidgetRef ref,
  InstalledPlugin installed,
) async {
  if (installed.hubSlug != null) return;
  final Map<String, TavoHubPlugin> found;
  try {
    found = await ref.read(tavoHubClientProvider).lookup([installed.id]);
  } catch (e) {
    debugPrint('[PluginHub] lookup after import failed: $e');
    return;
  }
  final hub = hubPluginToLink(installed, found);
  if (hub == null || !context.mounted) return;
  final name = installed
      .localizer(context.locale.toLanguageTag())
      .resolve(installed.manifest.name);
  final follow = await GlazeBottomSheet.show<bool>(
    context,
    title: name,
    bigInfo: BottomSheetBigInfo(
      icon: Icons.storefront_outlined,
      // The author is whatever name the hub shows, not a verified account:
      // naming it lets the user judge, and updates still ask before installing.
      description: 'plugins_hub_follow_desc'.tr(
        namedArgs: {'author': hub.author?.trim() ?? ''},
      ),
    ),
    items: [
      BottomSheetItem(
        label: 'btn_yes'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
      BottomSheetItem(
        label: 'btn_no'.tr(),
        centered: true,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
    ],
  );
  if (follow != true || !context.mounted) return;
  // The update check watches the library, so it looks this plugin up anew.
  await ref
      .read(pluginLibraryProvider.notifier)
      .setHubSlug(installed.id, hub.slug);
}
