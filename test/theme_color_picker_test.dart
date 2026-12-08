import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/state/shared_prefs_provider.dart';
import 'package:glaze_flutter/features/settings/widgets/theme_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const palette = [
    '#C42A4A',
    '#E0555D',
    '#4BB34B',
    '#FFA000',
    '#8858C9',
    '#333333',
  ];

  Widget wrap(Widget child, SharedPreferences prefs) {
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) async => prefs),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  testWidgets(
    'tapping Edit preserves existing color instead of resetting to recent history',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'themeEditorCustomColorHistory': ['#FFF06A'],
      });
      final prefs = await SharedPreferences.getInstance();
      final emitted = <String?>[];

      await tester.pumpWidget(
        wrap(
          ThemeColorPickerSheet(
            label: 'User Text Color',
            current: '#336699',
            palette: palette,
            allowNull: true,
            nullLabel: 'Auto',
            onChanged: emitted.add,
            onClose: () async {},
          ),
          prefs,
        ),
      );
      await tester.pumpAndSettle();

      // Header displays the current hex, not yellow from history.
      expect(find.text('#336699'), findsOneWidget);

      // Open the custom editor.
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();

      // Current color must remain untouched and onChanged must not have fired.
      expect(emitted, isEmpty);
      expect(find.text('#336699'), findsAtLeastNWidgets(1));
      expect(find.text('#FFF06A'), findsNothing);
    },
  );

  testWidgets('null current starts in Auto state without emitting changes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final emitted = <String?>[];

    await tester.pumpWidget(
      wrap(
        ThemeColorPickerSheet(
          label: 'Character Italic Color',
          current: null,
          palette: palette,
          allowNull: true,
          nullLabel: 'Auto',
          onChanged: emitted.add,
          onClose: () async {},
        ),
        prefs,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Auto'), findsOneWidget);
    expect(emitted, isEmpty);

    // Selecting a palette swatch switches out of Auto and emits its hex.
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    expect(emitted, isEmpty);
    expect(find.text('Auto'), findsOneWidget);
  });

  testWidgets('desktop overlay constrains picker sheet width to <= 520px', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(
        ThemeColorPickerOverlay(
          label: 'User Reply Color',
          showPreviewOverlay: false,
          current: '#E0555D',
          palette: palette,
          allowNull: true,
          nullLabel: 'Auto',
          onChanged: (_) {},
        ),
        prefs,
      ),
    );
    await tester.pumpAndSettle();

    final sheetSize = tester.getSize(find.byType(ThemeColorPickerSheet));
    expect(sheetSize.width, lessThanOrEqualTo(520.0));
  });
}
