import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/settings/app_features_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/built_in_themes.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';

void main() {
  group('GlazeAppLayout.fromJson', () {
    test('an empty object is the classic layout', () {
      expect(GlazeAppLayout.fromJson(const {}), GlazeAppLayout.glaze);
      expect(GlazeAppLayout.fromJson(null), GlazeAppLayout.glaze);
    });

    test('a base brings all of its switches', () {
      expect(
        GlazeAppLayout.fromJson(const {'base': 'glaze-r'}),
        GlazeAppLayout.glazeR,
      );
    });

    test('single keys override the base; bad values keep it', () {
      final layout = GlazeAppLayout.fromJson(const {
        'base': 'glaze-r',
        'transitions': 'platform',
        'navBar': 'sideways',
        'errors': 3,
      });
      expect(layout.transitions, AppTransitions.platform);
      expect(layout.navBar, AppNavBarStyle.bar);
      expect(layout.errors, AppErrorStyle.calm);
      expect(layout.headers, AppHeaderCase.sentence);
    });

    test('an unknown base falls back to glaze', () {
      expect(
        GlazeAppLayout.fromJson(const {'base': 'neon'}).base,
        kAppLayoutGlaze,
      );
    });
  });

  test('sanitize keeps only known keys with allowed values', () {
    expect(
      GlazeAppLayout.sanitize({
        'base': 'glaze-r',
        'navBar': 'bar',
        'headers': 'shouting',
        'script': 'alert(1)',
      }),
      {'base': 'glaze-r', 'navBar': 'bar'},
    );
    expect(GlazeAppLayout.sanitize('glaze-r'), isEmpty);
  });

  test('the preset round-trips appLayout through JSON', () {
    const preset = ThemePreset(
      id: 'x',
      name: 'x',
      appLayout: {'base': 'glaze-r', 'navBar': 'floating'},
    );
    final back = ThemePreset.fromJson(preset.toJson());
    expect(back.appLayoutValue.base, kAppLayoutGlazeR);
    expect(back.appLayoutValue.navBar, AppNavBarStyle.floating);
  });

  test('the theme carries the layout and its page transitions', () {
    final theme = AppTheme.dark(kGlazeRTheme);
    expect(theme.extension<GlazeAppLayout>(), GlazeAppLayout.glazeR);
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadeForwardsPageTransitionsBuilder>(),
    );
    final classic = AppTheme.dark(const ThemePreset(id: 'd', name: 'd'));
    expect(classic.extension<GlazeAppLayout>(), GlazeAppLayout.glaze);
  });

  test('Glaze R is a built-in theme credited to its author', () {
    expect(kBuiltInThemes, contains(kGlazeRTheme));
    expect(kGlazeRTheme.author, 'RafiHDW');
    expect(kGlazeRTheme.id, startsWith('builtin_'));
  });

  group('FeatureSet', () {
    test('recognises the ready-made sets', () {
      expect(FeatureSet.of(const {}), FeatureSet.full);
      expect(FeatureSet.of(FeatureSet.minimal.disabled), FeatureSet.minimal);
      expect(FeatureSet.of({AppFeature.imageGen}), FeatureSet.custom);
    });

    test('guided tours do not decide the set', () {
      expect(FeatureSet.of({AppFeature.guides}), FeatureSet.full);
      expect(
        FeatureSet.of({...FeatureSet.minimal.disabled, AppFeature.guides}),
        FeatureSet.minimal,
      );
    });

    test('minimal keeps the everyday chat features', () {
      final off = FeatureSet.minimal.disabled;
      for (final f in [
        AppFeature.memoryBook,
        AppFeature.lorebooks,
        AppFeature.regex,
        AppFeature.plugins,
      ]) {
        expect(off, isNot(contains(f)));
      }
      expect(off, contains(AppFeature.imageGen));
      expect(off, contains(AppFeature.extBlocks));
    });
  });
}
