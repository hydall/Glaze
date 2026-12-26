import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/shared_prefs_provider.dart';

/// Whether two or more plugin buttons floating over the chat are gathered
/// under one button (the dock in `plugin_host.js`). On by default; single
/// plugins are kept out of it with `InstalledPlugin.docked`.
final pluginDockProvider = NotifierProvider<PluginDockNotifier, bool>(
  PluginDockNotifier.new,
);

class PluginDockNotifier extends Notifier<bool> {
  static const prefsKey = 'gz_plugin_dock';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider).value;
    return prefs?.getBool(prefsKey) ?? true;
  }

  Future<void> set(bool value) async {
    state = value;
    final prefs = await ref.read(sharedPreferencesProvider.future);
    await prefs.setBool(prefsKey, value);
  }
}
