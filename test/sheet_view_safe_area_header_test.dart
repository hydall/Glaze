import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/shared/widgets/sheet_view.dart';
import 'package:glaze_flutter/shared/widgets/top_edge_blur.dart';

/// The header of an expanded sheet clears the status bar exactly once, whoever
/// does it, and the scrim under it stays solid behind the title.
void main() {
  const screen = 1000.0;
  const statusBar = 60.0;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpSheet(
    WidgetTester tester, {
    required bool useSafeArea,
    bool startExpanded = true,
  }) async {
    tester.view.physicalSize = const Size(600, screen);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: statusBar);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: useSafeArea,
                  builder: (_) => SheetView(
                    title: 'Title',
                    startExpanded: startExpanded,
                    body: const Text('body'),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  double titleTop(WidgetTester tester) =>
      tester.getTopLeft(find.text('Title')).dy;

  /// Screen position down to which the scrim is at full strength.
  double solidUntil(WidgetTester tester) {
    final finder = find.byType(TopEdgeBlur);
    final strip = tester.widget<TopEdgeBlur>(finder);
    return tester.getTopLeft(finder).dy + strip.height * strip.fadeStart;
  }

  testWidgets('a safe-area route does not pad the status bar twice', (
    tester,
  ) async {
    await pumpSheet(tester, useSafeArea: false);
    final expected = titleTop(tester);
    await tester.pumpWidget(const SizedBox());

    await pumpSheet(tester, useSafeArea: true);
    expect(tester.getTopLeft(find.byType(SheetView)).dy, statusBar);
    expect(titleTop(tester), moreOrLessEquals(expected, epsilon: 0.01));
  });

  testWidgets('the keyboard lift does not pad the status bar twice', (
    tester,
  ) async {
    await pumpSheet(tester, useSafeArea: true, startExpanded: false);
    final offset =
        titleTop(tester) - tester.getTopLeft(find.byType(SheetView)).dy;
    tester.view.viewInsets = const FakeViewPadding(bottom: 400);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(SheetView)).dy, statusBar);
    expect(
      titleTop(tester) - statusBar,
      moreOrLessEquals(offset, epsilon: 0.01),
    );
  });

  for (final useSafeArea in [false, true]) {
    testWidgets('the scrim is solid behind the title '
        '(useSafeArea: $useSafeArea)', (tester) async {
      await pumpSheet(tester, useSafeArea: useSafeArea, startExpanded: false);
      expect(
        solidUntil(tester),
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Title')).dy),
      );

      // Snapping open runs on height ticks alone, without rebuilding the
      // sheet: the strip has to follow the status-bar pad by itself.
      await tester.tapAt(
        tester.getTopLeft(find.byType(SheetView)) + const Offset(300, 12),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(SheetView)).dy,
        useSafeArea ? statusBar : 0,
      );
      expect(
        solidUntil(tester),
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Title')).dy),
      );
    });
  }
}
