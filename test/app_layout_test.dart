import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/settings/app_features_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_skin.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/built_in_themes.dart';
import 'package:glaze_flutter/shared/theme/screen_style.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/skins/glaze_r/skin.dart' as glaze_r;

void main() {
  // The app registers installed layouts at start; tests do it by hand.
  setUp(() => AppSkins.register(glaze_r.skin));
  tearDown(() => AppSkins.unregister(glaze_r.skin.id));

  group('AppSkins', () {
    test('the framework knows only the classic layout by itself', () {
      AppSkins.unregister(glaze_r.skin.id);
      expect(AppSkins.all.map((s) => s.id), [kAppLayoutGlaze]);
      expect(AppSkins.named('glaze-r'), same(glazeSkin));
    });

    test('a layout registers itself and brings its themes', () {
      const theme = ThemePreset(id: 'builtin_test_skin', name: 'Test');
      const skin = AppSkin(
        id: 'test-skin',
        name: 'Test skin',
        layout: GlazeAppLayout(
          base: 'test-skin',
          navBar: AppNavBarStyle.floating,
          headers: AppHeaderCase.upper,
          sheetEdge: AppSheetEdge.hairline,
          errors: AppErrorStyle.calm,
          transitions: AppTransitions.platform,
        ),
        shellBranches: {'lab': 2},
        themes: [theme],
      );
      AppSkins.register(skin);
      addTearDown(() => AppSkins.unregister(skin.id));
      expect(AppSkins.named('test-skin'), same(skin));
      expect(kBuiltInThemes, contains(theme));
      expect(AppSkins.shellBranch('lab'), 2);
      expect(
        GlazeAppLayout.fromJson(const {'base': 'test-skin'}).navBar,
        AppNavBarStyle.floating,
      );
    });

    test('the classic layout cannot be replaced', () {
      expect(() => AppSkins.register(glazeSkin), throwsArgumentError);
    });
  });

  group('GlazeAppLayout.fromJson', () {
    test('an empty object is the classic layout', () {
      expect(GlazeAppLayout.fromJson(const {}), GlazeAppLayout.glaze);
      expect(GlazeAppLayout.fromJson(null), GlazeAppLayout.glaze);
    });

    test('a base brings all of its switches', () {
      expect(
        GlazeAppLayout.fromJson(const {'base': 'glaze-r'}),
        glaze_r.glazeRLayout,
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

    test('import keeps an id this build has not installed', () {
      expect(GlazeAppLayout.sanitize({'base': 'neon'}), {'base': 'neon'});
      expect(GlazeAppLayout.sanitize({'base': 'Bad Id!'}), isEmpty);
      const preset = ThemePreset(
        id: 'n',
        name: 'n',
        appLayout: {'base': 'neon'},
      );
      expect(ThemePreset.fromJson(preset.toJson()).appLayout, {'base': 'neon'});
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
    expect(back.appLayoutValue.base, glaze_r.kAppLayoutGlazeR);
    expect(back.appLayoutValue.navBar, AppNavBarStyle.floating);
  });

  test('the theme carries the layout and its page transitions', () {
    final theme = AppTheme.dark(glaze_r.kGlazeRTheme);
    expect(theme.extension<GlazeAppLayout>(), glaze_r.glazeRLayout);
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadeForwardsPageTransitionsBuilder>(),
    );
    final classic = AppTheme.dark(const ThemePreset(id: 'd', name: 'd'));
    expect(classic.extension<GlazeAppLayout>(), GlazeAppLayout.glaze);
  });

  test('Glaze R is a built-in theme credited to its author', () {
    expect(kBuiltInThemes, contains(glaze_r.kGlazeRTheme));
    expect(glaze_r.kGlazeRTheme.author, 'RafiHDW');
    expect(glaze_r.kGlazeRTheme.id, startsWith('builtin_'));
  });

  group('per-screen styling', () {
    const json = {
      'base': 'glaze',
      'screens': {
        '/characters': {
          'preset': {
            'accentColor': '#7FB3FF',
            'elementOpacity': 1,
            'name': 'hijack',
            'bgImage': '/etc/passwd',
          },
          'app': {'headers': 'sentence', 'base': 'glaze-r'},
        },
        'characters': {
          'preset': {'accentColor': '#000000'},
        },
        '/empty': {
          'preset': {'script': 1},
        },
      },
    };

    test('sanitize keeps routes, look values and switches only', () {
      expect(GlazeAppLayout.sanitize(json), {
        'base': 'glaze',
        'screens': {
          '/characters': {
            'preset': {'accentColor': '#7FB3FF', 'elementOpacity': 1},
            'app': {'headers': 'sentence'},
          },
        },
      });
    });

    test('a screen overrides switches but never the base', () {
      final layout = GlazeAppLayout.fromJson(json);
      final style = layout.screens['/characters']!;
      final screen = layout.forScreen(style);
      expect(screen.headers, AppHeaderCase.sentence);
      expect(screen.base, kAppLayoutGlaze);
      expect(screen.navBar, layout.navBar);
      expect(screen.screens, layout.screens);
    });

    test('the merged preset takes the screen values over the theme', () {
      const theme = ThemePreset(id: 't', name: 'T', accentColor: '#FF0000');
      final layout = GlazeAppLayout.fromJson(json);
      final merged = mergeScreenPreset(theme, layout.screens['/characters']!);
      expect(merged.accentColor, '#7FB3FF');
      expect(merged.elementOpacity, 1);
      expect(merged.id, 't');
      expect(merged.name, 'T');
    });

    test('screens survive the preset JSON round trip', () {
      final preset = ThemePreset(
        id: 'x',
        name: 'x',
        appLayout: GlazeAppLayout.sanitize(json),
      );
      final back = ThemePreset.fromJson(preset.toJson());
      expect(back.appLayoutValue, GlazeAppLayout.fromJson(json));
      expect(back.appLayoutValue.screens.keys, ['/characters']);
    });

    testWidgets('ScreenStyleScope restyles only the named screen', (
      tester,
    ) async {
      final preset = ThemePreset(
        id: 'x',
        name: 'x',
        themeMode: kThemeModeDark,
        accentColor: '#FF0000',
        appLayout: GlazeAppLayout.sanitize(json),
      );
      Color? styled;
      Color? plain;
      final notifier = ThemeNotifier(
        storageFactory: () => Completer<ThemePresetStore>().future,
      );
      // ignore: invalid_use_of_protected_member
      notifier.state = ThemeSettings(activePreset: preset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [themeProvider.overrideWith((ref) => notifier)],
          child: MaterialApp(
            theme: AppTheme.dark(preset),
            home: Column(
              children: [
                ScreenStyleScope(
                  screen: '/characters',
                  child: Builder(
                    builder: (context) {
                      styled = Theme.of(context).colorScheme.primary;
                      return const SizedBox();
                    },
                  ),
                ),
                ScreenStyleScope(
                  screen: '/menu',
                  child: Builder(
                    builder: (context) {
                      plain = Theme.of(context).colorScheme.primary;
                      return const SizedBox();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(plain, AppTheme.dark(preset).colorScheme.primary);
      expect(styled, isNot(plain));
    });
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
