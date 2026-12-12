import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/character_list/widgets/fitted_card_name.dart';
import 'package:glaze_flutter/features/character_list/widgets/hero_name_marquee.dart';

void main() {
  group('fitCardNameFontSize', () {
    const style = TextStyle(fontSize: 15, fontWeight: FontWeight.w700);

    double fit(
      String name, {
      double maxWidth = 150,
      TextScaler? scale,
      double? grow,
    }) => fitCardNameFontSize(
      growFontSize: grow,
      name: name,
      style: style,
      maxWidth: maxWidth,
      maxLines: 2,
      minFontSize: 11,
      textDirection: TextDirection.ltr,
      textScaler: scale ?? TextScaler.noScaling,
    );

    test('a short name keeps the base size when growing is off', () {
      expect(fit('Ann'), 15);
    });

    test('a short name grows up to the cap', () {
      expect(fit('Ann', grow: 20), 20);
    });

    test('a growing name stops while it still fits on one line', () {
      // Ahem: 8 glyphs at 15 = 120 px of 150, so one line holds up to 18.5.
      final size = fit('Abcdefgh', grow: 20);
      expect(size, greaterThan(15));
      expect(size * 8, lessThanOrEqualTo(150));
      expect((size + 0.5) * 8, greaterThan(150));
    });

    test('a name that already wraps at the base size does not grow', () {
      expect(fit('Abcdefgh Ijklmnop', grow: 20), lessThanOrEqualTo(15));
    });

    test('a name too long for two lines shrinks, but not below the floor', () {
      final size = fit('Alexandria Konstantinopolskaya Vandersmoot');
      expect(size, lessThan(15));
      expect(size, greaterThanOrEqualTo(11));
    });

    test('a hopeless name stops at the floor', () {
      expect(fit('Name ' * 40), 11);
    });

    test('a single long word shrinks instead of breaking mid-word', () {
      // Ahem glyphs are fontSize wide: 12 letters need 180 px at 15.
      final size = fit('Abcdefghijkl', maxWidth: 150);
      expect(size, lessThanOrEqualTo(12.5));
    });

    test('a larger system font shrinks sooner', () {
      const name = 'Abcdefgh Ijkl';
      expect(
        fit(name, scale: const TextScaler.linear(1.5)),
        lessThan(fit(name)),
      );
    });
  });

  group('heroMarqueeOffset', () {
    double offset(double ms) => heroMarqueeOffset(
      elapsedMs: ms,
      distance: 100,
      holdMs: 1000,
      scrollMs: 2000,
    );

    test('a name that fits never moves', () {
      expect(
        heroMarqueeOffset(
          elapsedMs: 1500,
          distance: 0,
          holdMs: 1000,
          scrollMs: 2000,
        ),
        0,
      );
    });

    test('rests, then runs one full lap and starts over', () {
      expect(offset(0), 0);
      expect(offset(999), 0);
      expect(offset(2000), 50);
      expect(offset(2999), closeTo(100, 0.1));
      expect(offset(3000), 0);
      expect(offset(3000 + 2000), 50);
    });
  });

  group('HeroNameMarquee', () {
    Future<void> pump(WidgetTester tester, String name) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: HeroNameMarquee(
              name: name,
              style: const TextStyle(fontSize: 20),
            ),
          ),
        ),
      ),
    );

    testWidgets('a name that fits is shown once and stays put', (tester) async {
      await pump(tester, 'Ann');
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Ann'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Ann')).dx, 16);
    });

    testWidgets('a long name stays on one line and runs as a tape', (
      tester,
    ) async {
      const name = 'A very long character name that will not fit';
      await pump(tester, name);
      await tester.pump();
      final copies = find.text(name);
      expect(copies, findsNWidgets(2));
      // One line tall.
      expect(tester.getSize(copies.first).height, lessThan(40));
      expect(tester.getTopLeft(copies.first).dx, 16);

      await tester.pump(kHeroMarqueeHold + const Duration(seconds: 2));
      expect(tester.getTopLeft(copies.first).dx, lessThan(16));

      // Leave the tree so the ticker is disposed.
      await tester.pumpWidget(const SizedBox());
    });
  });
}
