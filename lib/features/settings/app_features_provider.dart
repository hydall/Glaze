import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/state/pipeline_settings_provider.dart';
import '../guides/guide_service.dart';
import 'app_settings_provider.dart';

/// A part of the app the reader can switch off so it stops showing up in the
/// interface: its tiles, drawer items, tabs and settings rows go away.
///
/// Turning a feature off hides it; it deletes nothing. Data the feature wrote
/// (image-gen settings, ExtBlocks, plugins, embeddings…) stays in the
/// database and comes back as it was when the feature is turned on again.
///
/// [toolIds] are the ids the feature owns in the Tools catalog
/// (`tools_tile_models.dart`) and the chat drawer catalog
/// (`magic_drawer_catalog.dart`); both use the same ids.
enum AppFeature {
  memoryBook('memory', Icons.auto_stories_outlined, ['memory']),
  lorebooks('lorebooks', Icons.menu_book_outlined, ['lorebooks']),
  regex('regex', Icons.code_rounded, ['regex']),
  plugins('plugins', Icons.widgets_outlined, ['plugins']),
  promptInspector('inspector', Icons.manage_search_rounded, ['inspector']),
  extBlocks('ext_blocks', Icons.view_agenda_outlined, ['ext-blocks']),
  imageGen('image_gen', Icons.image_outlined, ['image-gen']),
  smartSearch('smart_search', Icons.hub_outlined, ['embeddings']),
  modelTools('model_tools', Icons.handyman_outlined, []),
  translator('translator', Icons.translate_rounded, []),
  guides('guides', Icons.school_outlined, []),
  ourPicks('our_picks', Icons.auto_awesome_outlined, []);

  const AppFeature(this.id, this.icon, this.toolIds);

  /// Stored id and translation-key stem (`feature_<id>` / `feature_<id>_desc`).
  final String id;
  final IconData icon;
  final List<String> toolIds;

  String get labelKey => 'feature_$id';
  String get descKey => 'feature_${id}_desc';

  static AppFeature? byId(String id) {
    for (final f in values) {
      if (f.id == id) return f;
    }
    return null;
  }
}

/// The three ready-made sets onboarding offers.
enum FeatureSet {
  /// The everyday chat set: characters, chats, presets, personas, lorebooks,
  /// memory and plugins — what Janitor or Character.AI users expect, and what
  /// the Glaze-R fork keeps.
  minimal,

  /// Everything Glaze has.
  full,

  /// The reader picks.
  custom;

  /// What the set switches off. [custom] starts from the current choice.
  ///
  /// Guided tours are left out of every set: they are help, not a feature,
  /// and onboarding asks about them on their own step.
  Set<AppFeature> get disabled => switch (this) {
    FeatureSet.minimal => const {
      AppFeature.promptInspector,
      AppFeature.extBlocks,
      AppFeature.imageGen,
      AppFeature.smartSearch,
      AppFeature.modelTools,
      AppFeature.translator,
      AppFeature.ourPicks,
    },
    FeatureSet.full || FeatureSet.custom => const {},
  };

  /// The set [disabled] matches, or [custom] when it matches neither.
  static FeatureSet of(Set<AppFeature> disabled) {
    final features = disabled.difference(const {AppFeature.guides});
    bool same(Set<AppFeature> a) =>
        a.length == features.length && a.containsAll(features);
    if (same(FeatureSet.full.disabled)) return FeatureSet.full;
    if (same(FeatureSet.minimal.disabled)) return FeatureSet.minimal;
    return FeatureSet.custom;
  }
}

const _kDisabledFeaturesKey = 'disabledFeatures';

/// The features the reader switched off. Empty — everything on — until the
/// preference has loaded and on installs that never chose.
final disabledFeaturesProvider =
    AsyncNotifierProvider<DisabledFeaturesNotifier, Set<AppFeature>>(
      DisabledFeaturesNotifier.new,
    );

/// Whether [feature] shows in the interface. Reads as on while loading, so a
/// cold start never hides something the reader uses.
final featureEnabledProvider = Provider.family<bool, AppFeature>(
  (ref, feature) =>
      !(ref.watch(disabledFeaturesProvider).value?.contains(feature) ?? false),
);

/// Catalog ids (Tools tiles, chat drawer items) hidden by switched-off
/// features.
final hiddenToolIdsProvider = Provider<Set<String>>((ref) {
  final disabled = ref.watch(disabledFeaturesProvider).value ?? const {};
  return {for (final f in disabled) ...f.toolIds};
});

/// Whether the translator is in use: switched on in the API sheet's Agents
/// tab and not switched off in Settings → Features. A hidden translator
/// translates nothing, so no button, pin or automatic translation is left
/// behind that the reader can no longer reach to turn off.
final translationActiveProvider = Provider<bool>(
  (ref) =>
      ref.watch(featureEnabledProvider(AppFeature.translator)) &&
      ref.watch(pipelineSettingsProvider.select((p) => p.translation.enabled)),
);

class DisabledFeaturesNotifier extends AsyncNotifier<Set<AppFeature>> {
  @override
  Future<Set<AppFeature>> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDisabledFeaturesKey);
    final stored = <AppFeature>{};
    if (raw != null) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final id in list.whereType<String>()) {
            final f = AppFeature.byId(id);
            if (f != null) stored.add(f);
          }
        }
      } on FormatException {
        // A damaged value is the same as no choice: everything on.
      }
    }
    // Guides and Our Picks keep their own long-standing settings, which win
    // over what is stored here: they can be changed elsewhere too.
    stored
      ..remove(AppFeature.guides)
      ..remove(AppFeature.ourPicks);
    if (!await guidesEnabled(prefs)) stored.add(AppFeature.guides);
    // Watched: the Characters tab can dismiss Our Picks on its own.
    final showPicks = await ref.watch(
      appSettingsProvider.selectAsync((s) => s.showOurPicks),
    );
    if (!showPicks) stored.add(AppFeature.ourPicks);
    return stored;
  }

  /// Applies one of the ready-made sets, keeping the guided-tours answer.
  Future<void> applySet(FeatureSet set) async {
    final current = state.value ?? await future;
    await setDisabled({
      ...set.disabled,
      if (current.contains(AppFeature.guides)) AppFeature.guides,
    });
  }

  Future<void> setEnabled(AppFeature feature, bool enabled) async {
    final current = {...(state.value ?? await future)};
    enabled ? current.remove(feature) : current.add(feature);
    await setDisabled(current);
  }

  /// Replaces the whole choice — what onboarding's sets do.
  Future<void> setDisabled(Set<AppFeature> disabled) async {
    final next = Set<AppFeature>.unmodifiable(disabled);
    state = AsyncData(next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDisabledFeaturesKey,
      jsonEncode([for (final f in next) f.id]),
    );
    await setGuidesEnabled(!next.contains(AppFeature.guides));
    final settings = await ref.read(appSettingsProvider.future);
    final showPicks = !next.contains(AppFeature.ourPicks);
    if (settings.showOurPicks != showPicks) {
      await ref
          .read(appSettingsProvider.notifier)
          .save(settings.copyWith(showOurPicks: showPicks));
    }
  }
}
