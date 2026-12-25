import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/theme/app_colors.dart';
import '../../settings/app_features_provider.dart';
import '../../settings/features_screen.dart';
import 'onboarding_widgets.dart';

/// How much the reader has done AI roleplay before, as asked on the setup
/// step. Stored so later screens can tailor hints; it suggests a feature set.
enum RoleplayExperience {
  newcomer(Icons.waving_hand_outlined, FeatureSet.minimal),
  casual(Icons.chat_bubble_outline_rounded, FeatureSet.minimal),
  expert(Icons.tune_rounded, FeatureSet.full);

  const RoleplayExperience(this.icon, this.suggestedSet);

  final IconData icon;

  /// The feature set the step preselects for this answer.
  final FeatureSet suggestedSet;

  static const prefsKey = 'roleplayExperience';

  static Future<RoleplayExperience?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(prefsKey);
    for (final e in values) {
      if (e.name == id) return e;
    }
    return null;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, name);
  }
}

/// Onboarding's "Make Glaze yours" step: how experienced the reader is, then
/// which features they want — Minimal (the everyday chat set), Full Glaze, or
/// Custom with a switch per feature. Answering the first question preselects
/// a set; the reader can pick another one.
class OnboardingSetupStep extends ConsumerStatefulWidget {
  const OnboardingSetupStep({super.key});

  @override
  ConsumerState<OnboardingSetupStep> createState() =>
      _OnboardingSetupStepState();
}

class _OnboardingSetupStepState extends ConsumerState<OnboardingSetupStep> {
  RoleplayExperience? _experience;

  /// Custom is a choice of its own: picking it keeps the switches as they are
  /// and shows them, even while they still match one of the ready sets.
  bool _customOpen = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final experience = await RoleplayExperience.load();
    if (mounted && experience != null) {
      setState(() => _experience = experience);
    }
  }

  void _setExperience(RoleplayExperience experience) {
    setState(() {
      _experience = experience;
      _customOpen = false;
    });
    unawaited(experience.save());
    unawaited(
      ref
          .read(disabledFeaturesProvider.notifier)
          .applySet(experience.suggestedSet),
    );
  }

  void _setSet(FeatureSet set) {
    setState(() => _customOpen = set == FeatureSet.custom);
    if (set == FeatureSet.custom) return;
    unawaited(ref.read(disabledFeaturesProvider.notifier).applySet(set));
  }

  @override
  Widget build(BuildContext context) {
    final disabled = ref.watch(disabledFeaturesProvider).value ?? const {};
    final current = _customOpen ? FeatureSet.custom : FeatureSet.of(disabled);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel('onboarding_setup_experience_q'.tr()),
        for (final e in RoleplayExperience.values) ...[
          OnboardingChoiceCard(
            icon: e.icon,
            title: 'onboarding_experience_${e.name}'.tr(),
            subtitle: 'onboarding_experience_${e.name}_sub'.tr(),
            selected: _experience == e,
            onTap: () => _setExperience(e),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 14),
        _SectionLabel('onboarding_setup_features_q'.tr()),
        OnboardingChoiceCard(
          icon: Icons.chat_bubble_outline_rounded,
          title: 'features_set_minimal'.tr(),
          subtitle: 'onboarding_set_minimal_sub'.tr(),
          selected: current == FeatureSet.minimal,
          onTap: () => _setSet(FeatureSet.minimal),
        ),
        const SizedBox(height: 10),
        OnboardingChoiceCard(
          icon: Icons.auto_awesome_rounded,
          title: 'features_set_full'.tr(),
          subtitle: 'onboarding_set_full_sub'.tr(),
          selected: current == FeatureSet.full,
          onTap: () => _setSet(FeatureSet.full),
        ),
        const SizedBox(height: 10),
        OnboardingChoiceCard(
          icon: Icons.tune_rounded,
          title: 'features_set_custom'.tr(),
          subtitle: 'onboarding_set_custom_sub'.tr(),
          selected: current == FeatureSet.custom,
          onTap: () => _setSet(FeatureSet.custom),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: current == FeatureSet.custom
              ? const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: FeatureToggleGroups(),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 16),
        Text(
          'onboarding_setup_note'.tr(),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: context.cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
