import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/shell/desktop/desktop_floating_provider.dart';
import '../../shared/shell/shell_header_provider.dart';
import '../../shared/widgets/glaze_scaffold.dart';
import '../../shared/widgets/menu_group.dart';
import 'app_features_provider.dart';

/// Opens Settings → Features: on desktop in a floating window, on phones as a
/// pushed route on the root navigator.
Future<void> openFeaturesScreen(BuildContext context) async {
  if (floatOnDesktop(context, 'features', push: true)) return;
  await Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const FeaturesScreen()));
}

/// Lets the reader switch whole features off so they stop showing up in the
/// interface. Nothing is deleted; see [AppFeature].
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topPad = DetachedShellHost.of(context)
        ? 0.0
        : MediaQuery.of(context).padding.top + 74.0;
    final bottomPad = MediaQuery.of(context).padding.bottom + 20.0;
    return GlazeScaffold(
      title: 'features_title'.tr(),
      showBackground: true,
      extendBodyBehindHeader: true,
      onBack: () => Navigator.of(context).pop(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(0, topPad + 8, 0, bottomPad),
        children: const [FeatureSetGroup(), FeatureToggleGroups()],
      ),
    );
  }
}

/// The three ready-made sets as a group of rows: Minimal, Full Glaze, Custom.
/// Custom is selected whenever the switches match neither of the others.
class FeatureSetGroup extends ConsumerWidget {
  const FeatureSetGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disabled = ref.watch(disabledFeaturesProvider).value ?? const {};
    final current = FeatureSet.of(disabled);
    return MenuGroup(
      header: 'features_set_title'.tr(),
      description: 'features_set_desc'.tr(),
      items: [
        for (final set in const [FeatureSet.minimal, FeatureSet.full])
          MenuItem(
            icon: set == FeatureSet.minimal
                ? Icons.chat_bubble_outline_rounded
                : Icons.auto_awesome_rounded,
            label: 'features_set_${set.name}'.tr(),
            subtitle: 'features_set_${set.name}_desc'.tr(),
            trailing: current == set
                ? Icon(
                    Icons.check_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  )
                : null,
            onTap: () => unawaited(
              ref.read(disabledFeaturesProvider.notifier).applySet(set),
            ),
          ),
      ],
    );
  }
}

/// One switch per [AppFeature], in three groups.
class FeatureToggleGroups extends ConsumerWidget {
  const FeatureToggleGroups({super.key});

  static const groups = <String, List<AppFeature>>{
    'features_group_chat': [
      AppFeature.memoryBook,
      AppFeature.lorebooks,
      AppFeature.regex,
      AppFeature.promptInspector,
      AppFeature.translator,
    ],
    'features_group_extras': [
      AppFeature.plugins,
      AppFeature.extBlocks,
      AppFeature.imageGen,
      AppFeature.smartSearch,
      AppFeature.modelTools,
    ],
    'features_group_help': [AppFeature.guides, AppFeature.ourPicks],
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disabled = ref.watch(disabledFeaturesProvider).value ?? const {};
    final notifier = ref.read(disabledFeaturesProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries)
          MenuGroup(
            header: group.key.tr(),
            items: [
              for (final feature in group.value)
                MenuSwitchItem(
                  label: feature.labelKey.tr(),
                  description: feature.descKey.tr(),
                  value: !disabled.contains(feature),
                  onChanged: (v) => unawaited(notifier.setEnabled(feature, v)),
                ),
            ],
          ),
      ],
    );
  }
}
