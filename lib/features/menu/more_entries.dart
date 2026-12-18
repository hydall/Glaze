import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/shell/desktop/desktop_floating_provider.dart';
import '../../shared/shell/desktop/desktop_glossary_popup.dart';
import '../../shared/shell/desktop/desktop_layout_provider.dart';
import '../../shared/theme/theme_provider.dart';
import '../catalog/widgets/third_party_providers_screen.dart';
import '../guides/widgets/guides_list_sheet.dart';
import '../settings/app_features_provider.dart';
import '../settings/app_settings_provider.dart';
import '../settings/features_screen.dart';
import '../tools/tools_screen.dart';
import '../tools/tools_tile_models.dart';
import 'menu_actions.dart';
import 'search/menu_search_entry.dart';

/// One place the More tab can take you, by a stable [id] a theme names it by
/// (`MoreGroup` in a theme's widgets). Glaze's own More screen and a theme's
/// reach the same screens and sheets through the same [open].
@immutable
class MoreEntry {
  final String id;
  final IconData icon;

  /// Drawn in place of [icon]: the active persona's avatar.
  final Widget? iconWidget;
  final String label;

  /// What the row is for, in a sentence.
  final String hint;

  /// A live value — the active persona, preset or theme — for rows that have
  /// one; null for the rest.
  final String? summary;

  /// Extra search terms that never render.
  final List<String> keywords;

  final void Function(BuildContext context) open;

  const MoreEntry({
    required this.id,
    required this.icon,
    required this.label,
    required this.hint,
    required this.open,
    this.iconWidget,
    this.summary,
    this.keywords = const [],
  });

  /// This row as a hit in the More search.
  MenuSearchEntry toSearchEntry() => MenuSearchEntry(
    title: label,
    description: hint,
    breadcrumb: ['menu_menu_title'.tr()],
    icon: icon,
    keywords: keywords,
    open: open,
  );
}

/// Ids of every entry [moreEntries] can return, in Glaze's order.
const kMoreEntryIds = [
  'personas',
  'presets',
  'api',
  'embeddings',
  'lorebooks',
  'regex',
  'stats',
  'image-gen',
  'ext-blocks',
  'plugins',
  'appearance',
  'settings',
  'features',
  'providers',
  'backups',
  'sync',
  'guides',
  'glossary',
  'onboarding',
  'logs',
  'about',
  'community',
];

/// The More tab's entries that are on right now: a switched-off feature's
/// row is left out. Watches what the rows show, so call it from a build.
List<MoreEntry> moreEntries(BuildContext context, WidgetRef ref) {
  final hiddenTools = ref.watch(hiddenToolIdsProvider);
  final persona = ref.watch(toolsActivePersonaProvider);
  final avatar = ref.watch(toolsPersonaAvatarProvider).value;
  final preset = ref.watch(toolsActivePresetProvider);
  final themeName = ref.watch(themeProvider.select((s) => s.activePreset.name));
  final guides = ref.watch(featureEnabledProvider(AppFeature.guides));
  final lang = ref.watch(
    appSettingsProvider.select((s) => s.value?.language ?? 'en'),
  );

  MoreEntry tool(ToolsTileDef def) {
    void open(BuildContext context) => launchToolsTile(context, ref, def.id);
    return switch (def.id) {
      'personas' => MoreEntry(
        id: def.id,
        icon: Icons.person_outline_rounded,
        iconWidget: avatar == null
            ? null
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  File(avatar),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.person_outline_rounded, size: 19),
                ),
              ),
        label: def.title,
        hint: 'more_personas_hint'.tr(),
        summary: persona?.name ?? 'label_default'.tr(),
        open: open,
      ),
      'presets' => MoreEntry(
        id: def.id,
        icon: Icons.tune_rounded,
        label: def.title,
        hint: 'more_presets_hint'.tr(),
        summary: preset?.name ?? 'label_default'.tr(),
        open: open,
      ),
      _ => MoreEntry(
        id: def.id,
        icon: _toolIcons[def.id] ?? def.icon ?? Icons.build_outlined,
        label: def.title,
        hint: def.subtitle,
        open: open,
      ),
    };
  }

  return [
    for (final def in buildToolsTileCatalog())
      if (!hiddenTools.contains(def.id)) tool(def),
    MoreEntry(
      id: 'appearance',
      icon: Icons.palette_outlined,
      label: 'section_appearance'.tr(),
      hint: 'theme_presets'.tr(),
      summary: themeName,
      keywords: const ['theme', 'тема', 'colors', 'цвета'],
      open: (context) => goOrFloat(context, 'theme-settings', push: true),
    ),
    MoreEntry(
      id: 'settings',
      icon: Icons.settings_outlined,
      label: 'menu_app_settings'.tr(),
      hint: 'menu_app_settings_hint'.tr(),
      keywords: const ['settings', 'настройки'],
      open: (context) => goOrFloat(context, 'settings', push: true),
    ),
    MoreEntry(
      id: 'features',
      icon: Icons.toggle_on_outlined,
      label: 'features_title'.tr(),
      hint: 'features_menu_hint'.tr(),
      open: openFeaturesScreen,
    ),
    MoreEntry(
      id: 'providers',
      icon: Icons.extension_outlined,
      label: 'menu_third_party_providers'.tr(),
      hint: 'menu_third_party_providers_hint'.tr(),
      keywords: const ['janitor', 'chub', 'catalog', 'каталог'],
      open: openThirdPartyProvidersScreen,
    ),
    MoreEntry(
      id: 'backups',
      icon: Icons.backup_outlined,
      label: 'menu_backups'.tr(),
      hint: 'menu_backups_hint'.tr(),
      keywords: const ['backup', 'export', 'import', 'бэкап'],
      open: (context) {
        if (!floatOnDesktop(context, 'backup', push: true)) {
          openBackupsSheet(context);
        }
      },
    ),
    MoreEntry(
      id: 'sync',
      icon: Icons.sync_rounded,
      label: 'menu_cloud_sync'.tr(),
      hint: 'menu_cloud_sync_hint'.tr(),
      keywords: const ['sync', 'cloud', 'синхронизация', 'облако'],
      open: (context) {
        if (!floatOnDesktop(context, 'sync', push: true)) {
          openCloudSyncSheet(context);
        }
      },
    ),
    if (guides)
      MoreEntry(
        id: 'guides',
        icon: Icons.school_rounded,
        label: 'guides_menu'.tr(),
        hint: 'guides_hint'.tr(),
        open: showGuidesList,
      ),
    MoreEntry(
      id: 'glossary',
      icon: Icons.help_outline_rounded,
      label: 'menu_glossary'.tr(),
      hint: 'menu_glossary_hint'.tr(),
      open: (context) => _openGlossary(context, ref),
    ),
    MoreEntry(
      id: 'onboarding',
      icon: Icons.replay_rounded,
      label: 'onboarding_replay'.tr(),
      hint: 'onboarding_replay_hint'.tr(),
      open: replayOnboarding,
    ),
    MoreEntry(
      id: 'logs',
      icon: Icons.receipt_long_outlined,
      label: 'logs_title'.tr(),
      hint: 'logs_menu_hint'.tr(),
      keywords: const ['logs', 'crash', 'логи', 'сбой'],
      open: (context) => goOrFloat(context, 'logs', push: true),
    ),
    MoreEntry(
      id: 'about',
      icon: Icons.info_outline_rounded,
      label: 'menu_about'.tr(),
      hint: 'menu_about_hint'.tr(),
      keywords: const ['version', 'версия'],
      open: (context) => goOrFloat(context, 'about', push: true),
    ),
    MoreEntry(
      id: 'community',
      icon: Icons.forum_outlined,
      label: (lang == 'en' ? 'about_discord' : 'about_telegram').tr(),
      hint: 'about_join_community'.tr(),
      open: (_) => _openLink(
        lang == 'en'
            ? 'https://discord.gg/jnGhd7p6Ht'
            : 'https://t.me/glazeapp',
      ),
    ),
  ];
}

/// Line icons for the tools, where the Tools grid draws artwork.
const _toolIcons = <String, IconData>{
  'api': Icons.cloud_outlined,
  'lorebooks': Icons.menu_book_outlined,
  'regex': Icons.code_rounded,
  'stats': Icons.bar_chart_rounded,
  'image-gen': Icons.image_outlined,
  'ext-blocks': Icons.view_agenda_outlined,
};

/// The glossary: a screen on a phone, a popup that toggles on desktop.
void _openGlossary(BuildContext context, WidgetRef ref) {
  if (!isDesktopLayout(context)) {
    context.push('/menu/glossary');
  } else if (ref.read(glossaryPopupVisibleProvider)) {
    ref.read(glossaryPopupVisibleProvider.notifier).state = false;
  } else {
    openGlossaryPopup(ref);
  }
}

Future<void> _openLink(String url) async {
  final uri = Uri.parse(url);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
