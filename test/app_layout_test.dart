import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/settings/app_features_provider.dart';
import 'package:glaze_flutter/shared/theme/app_layout.dart';
import 'package:glaze_flutter/shared/theme/app_theme.dart';
import 'package:glaze_flutter/shared/theme/screen_style.dart';
import 'package:glaze_flutter/shared/theme/theme_preset.dart';
import 'package:glaze_flutter/shared/theme/theme_preset_storage.dart';
import 'package:glaze_flutter/shared/theme/theme_provider.dart';
import 'package:glaze_flutter/shared/widgets/glass_surface.dart';
import 'package:glaze_flutter/shared/widgets/glaze_scaffold.dart';

void main() {
  group('GlazeAppLayout.fromJson', () {
    test('an empty object is the classic layout', () {
      expect(GlazeAppLayout.fromJson(const {}), GlazeAppLayout.glaze);
      expect(GlazeAppLayout.fromJson(null), GlazeAppLayout.glaze);
    });

    test('a theme sets single switches; bad values keep the classic one', () {
      final layout = GlazeAppLayout.fromJson(const {
        'transitions': 'fade',
        'navBar': 'sideways',
        'errors': 3,
        'headers': 'sentence',
      });
      expect(layout.transitions, AppTransitions.fade);
      expect(layout.navBar, AppNavBarStyle.floating);
      expect(layout.errors, AppErrorStyle.strip);
      expect(layout.headers, AppHeaderCase.sentence);
    });

    test('Glaze names no layout: a base is just an unknown key', () {
      expect(
        GlazeAppLayout.fromJson(const {'base': 'anything'}),
        GlazeAppLayout.glaze,
      );
      expect(GlazeAppLayout.sanitize({'base': 'anything'}), isEmpty);
    });
  });

  test('sanitize keeps only known keys with allowed values', () {
    expect(
      GlazeAppLayout.sanitize({
        'navBar': 'bar',
        'appBar': 'flat',
        'headers': 'shouting',
        'script': 'alert(1)',
      }),
      {'navBar': 'bar', 'appBar': 'flat'},
    );
    expect(GlazeAppLayout.sanitize('bar'), isEmpty);
  });

  test('the preset round-trips appLayout through JSON', () {
    const preset = ThemePreset(
      id: 'x',
      name: 'x',
      appLayout: {'navBar': 'bar', 'transitions': 'fade'},
    );
    final back = ThemePreset.fromJson(preset.toJson());
    expect(back.appLayoutValue.navBar, AppNavBarStyle.bar);
    expect(back.appLayoutValue.transitions, AppTransitions.fade);
  });

  test('the theme carries the layout and its page transitions', () {
    const preset = ThemePreset(
      id: 'f',
      name: 'f',
      appLayout: {'transitions': 'fade'},
    );
    final theme = AppTheme.dark(preset);
    expect(theme.extension<GlazeAppLayout>(), preset.appLayoutValue);
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<FadeForwardsPageTransitionsBuilder>(),
    );
    final classic = AppTheme.dark(const ThemePreset(id: 'd', name: 'd'));
    expect(classic.extension<GlazeAppLayout>(), GlazeAppLayout.glaze);
  });

  testWidgets('appBar: flat draws every header as a plain bar', (tester) async {
    Future<void> pump(Map<String, dynamic> layout) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(
            ThemePreset(id: 'f', name: 'f', appLayout: layout),
          ),
          home: GlazeScaffold(
            title: 'Settings',
            showBackground: false,
            body: const SizedBox(),
          ),
        ),
      ),
    );

    await pump(const {'appBar': 'flat'});
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byType(GlassSurface), findsNothing);
    expect(tester.widget<Text>(find.text('Settings')).style?.fontSize, 22);
    // Flat, the bar keeps its own gutter and sits at the top edge.
    expect(tester.getTopLeft(find.byType(GlazeAppBar)).dy, 0);

    await pump(const {});
    await tester.pumpAndSettle(); // the theme change animates
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    expect(find.byType(GlassSurface), findsWidgets);
  });

  group('per-screen styling', () {
    const json = {
      'screens': {
        '/characters': {
          'preset': {
            'accentColor': '#7FB3FF',
            'elementOpacity': 1,
            'name': 'hijack',
            'bgImage': '/etc/passwd',
          },
          'app': {'headers': 'sentence', 'navBar': 'wobbly'},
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
        'screens': {
          '/characters': {
            'preset': {'accentColor': '#7FB3FF', 'elementOpacity': 1},
            'app': {'headers': 'sentence'},
          },
        },
      });
    });

    test('a screen overrides switches and keeps the screen map', () {
      final layout = GlazeAppLayout.fromJson(json);
      final style = layout.screens['/characters']!;
      final screen = layout.forScreen(style);
      expect(screen.headers, AppHeaderCase.sentence);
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
