import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/api_config.dart';
import '../../../core/models/preset.dart';
import '../../../core/state/active_selection_provider.dart';
import '../../../shared/shell/desktop/desktop_layout_provider.dart';
import '../../../shared/shell/desktop/sidebar_sheet_provider.dart';
import '../../../shared/widgets/glaze_sheet.dart';
import '../../../shared/widgets/preset_switcher.dart';
import '../../presets/preset_list_provider.dart';
import '../../presets/preset_list_screen.dart';
import '../../settings/api_list_provider.dart';
import '../../settings/api_settings_screen.dart';
import '../services/drawer_item_launcher.dart';

/// Opens a 1-tap switcher sheet for writing presets from chat.
Future<void> showChatPresetSwitcher(
  BuildContext context,
  WidgetRef ref, {
  required String charId,
  required String? sessionId,
}) async {
  final presets = ref.read(presetListProvider).value ?? const <Preset>[];
  if (presets.isEmpty) {
    await DrawerItemLauncher(ref: ref, charId: charId).open(context, 'presets');
    return;
  }

  await PresetSwitcher.show(
    context,
    title: 'tab_presets'.tr(),
    addAction: PresetSwitcherAction(
      icon: Icons.tune_rounded,
      label: 'tab_presets'.tr(),
      closesSwitcher: true,
      onTap: () => _openPresetManager(context, ref, charId),
    ),
    entriesBuilder: (_, sheetRef) {
      final list = sheetRef.watch(presetListProvider).value ?? const <Preset>[];
      final effective = sheetRef.watch(
        effectivePresetForChatProvider((charId: charId, sessionId: sessionId)),
      );
      final connections = sheetRef.watch(presetConnectionsProvider);
      final chatBound = sessionId != null ? connections.chat[sessionId] : null;
      final charBound = connections.character[charId];

      return [
        for (final preset in list)
          PresetSwitcherEntry(
            id: preset.id,
            label: preset.name.isNotEmpty ? preset.name : 'unnamed_entry'.tr(),
            sublabel: _presetSublabel(
              preset,
              isChatBound: chatBound == preset.id,
              isCharBound: charBound == preset.id,
            ),
            isActive: effective?.id == preset.id,
            onSelect: () => _applyPresetSelection(
              sheetRef,
              presetId: preset.id,
              charId: charId,
              sessionId: sessionId,
              connections: connections,
            ),
          ),
      ];
    },
  );
}

String? _presetSublabel(
  Preset preset, {
  required bool isChatBound,
  required bool isCharBound,
}) {
  if (isChatBound) return 'tab_dialogs'.tr();
  if (isCharBound) return 'header_characters'.tr();
  final enabledBlocks = preset.blocks.where((b) => b.enabled).length;
  if (enabledBlocks > 0) return 'preset_blocks_n'.plural(enabledBlocks);
  return null;
}

void _applyPresetSelection(
  WidgetRef ref, {
  required String presetId,
  required String charId,
  required String? sessionId,
  required PresetConnections connections,
}) {
  if (sessionId != null &&
      (connections.chat.containsKey(sessionId) ||
          connections.character.containsKey(charId))) {
    unawaited(setPresetConnection(ref, 'chat', sessionId, presetId));
    return;
  }
  unawaited(setActivePreset(ref, presetId));
}

void _openPresetManager(BuildContext context, WidgetRef ref, String charId) {
  if (isDesktopLayout(context)) {
    togglePanelInRightSidebar(
      ref,
      SidebarPanel(
        id: 'presets',
        builder: (_) => PresetListScreen(startExpanded: true, charId: charId),
      ),
    );
    return;
  }
  unawaited(
    showGlazeSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      isScrollControlled: true,
      builder: (_) => PresetListScreen(charId: charId),
    ),
  );
}

/// Opens a 1-tap switcher sheet for API connections from chat.
Future<void> showChatApiSwitcher(
  BuildContext context,
  WidgetRef ref, {
  required String charId,
}) async {
  final configs = ref.read(apiListProvider).value ?? const <ApiConfig>[];
  if (configs.isEmpty) {
    await DrawerItemLauncher(ref: ref, charId: charId).open(context, 'api');
    return;
  }

  await PresetSwitcher.show(
    context,
    title: 'settings_api_configs_title'.tr(),
    addAction: PresetSwitcherAction(
      icon: Icons.tune_rounded,
      label: 'tab_api'.tr(),
      closesSwitcher: true,
      onTap: () => _openApiManager(context, ref),
    ),
    entriesBuilder: (_, sheetRef) {
      final list = sheetRef.watch(apiListProvider).value ?? const <ApiConfig>[];
      final active = sheetRef.watch(activeApiConfigProvider);

      return [
        for (final config in list)
          PresetSwitcherEntry(
            id: config.id,
            label: config.name.isNotEmpty
                ? config.name
                : config.model.isNotEmpty
                ? config.model
                : 'unnamed_entry'.tr(),
            sublabel: _apiSublabel(config),
            isActive: active?.id == config.id,
            onSelect: () => unawaited(setActiveApiConfig(sheetRef, config.id)),
          ),
      ];
    },
  );
}

String? _apiSublabel(ApiConfig config) {
  final parts = <String>[
    if (config.model.isNotEmpty) config.model,
    if (config.endpoint.isNotEmpty)
      config.endpoint.replaceAll(RegExp(r'https?://'), '').split('/').first,
  ];
  return parts.isEmpty ? null : parts.join(' • ');
}

void _openApiManager(BuildContext context, WidgetRef ref) {
  if (isDesktopLayout(context)) {
    togglePanelInRightSidebar(
      ref,
      SidebarPanel(
        id: 'api',
        builder: (_) => const ApiSettingsScreen(startExpanded: true),
      ),
    );
    return;
  }
  unawaited(
    showGlazeSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      isScrollControlled: true,
      builder: (_) => const ApiSettingsScreen(),
    ),
  );
}
