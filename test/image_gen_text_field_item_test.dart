import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/features/image_gen/services/image_seed.dart';
import 'package:glaze_flutter/features/image_gen/widgets/rows.dart';

import 'helpers/pump_localized.dart';

/// The numeric image-gen fields (CFG scale, steps, denoising…) hand the parsed
/// and clamped value back to the field. Writing it into the field mid-edit
/// threw away what was being typed: typing "0.5" into CFG scale (minimum 1)
/// turned the "0" into "1" before the dot could be typed.
class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  double cfg = 7;

  String get text =>
      cfg == cfg.roundToDouble() ? cfg.toStringAsFixed(0) : '$cfg';

  void set(double v) => setState(() => cfg = v);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ImageGenTextFieldItem(
          label: 'CFG scale',
          value: text,
          onChanged: (v) {
            final parsed = double.tryParse(v.trim());
            set(parsed == null ? cfg : parsed.clamp(1, 30).toDouble());
          },
        ),
        const TextField(key: Key('other')),
      ],
    );
  }
}

void main() {
  Finder field() => find.byType(EditableText).first;
  String fieldText(WidgetTester tester) =>
      tester.widget<EditableText>(field()).controller.text;

  testWidgets('keeps the typed text while the field is focused', (
    tester,
  ) async {
    await pumpLocalized(tester, const _Host());
    final host = tester.state<_HostState>(find.byType(_Host));

    await tester.tap(field());
    await tester.enterText(field(), '0');
    await tester.pump();
    expect(host.cfg, 1);
    expect(fieldText(tester), '0');

    await tester.enterText(field(), '0.5');
    await tester.pump();
    expect(fieldText(tester), '0.5');

    await tester.enterText(field(), '4.5');
    await tester.pump();
    expect(host.cfg, 4.5);
    expect(fieldText(tester), '4.5');
  });

  testWidgets('shows the stored value once the field loses focus', (
    tester,
  ) async {
    await pumpLocalized(tester, const _Host());
    final host = tester.state<_HostState>(find.byType(_Host));

    await tester.tap(field());
    await tester.enterText(field(), '45');
    await tester.pump();
    expect(host.cfg, 30);
    expect(fieldText(tester), '45');

    await tester.tap(find.byKey(const Key('other')));
    await tester.pump();
    expect(fieldText(tester), '30');
  });

  testWidgets('follows a value changed from outside while unfocused', (
    tester,
  ) async {
    await pumpLocalized(tester, const _Host());
    final host = tester.state<_HostState>(find.byType(_Host));

    host.set(12);
    await tester.pump();
    expect(fieldText(tester), '12');
  });

  testWidgets('an emptied field is a random seed', (tester) async {
    var seed = 123456789;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => imageGenSeedField(
              seed: seed,
              onChanged: (next) => setState(() => seed = next),
            ),
          ),
        ),
      ),
    );
    final field = find.byType(EditableText);
    // Erased digit by digit, as with a keyboard.
    for (var text = '$seed'; text.isNotEmpty;) {
      text = text.substring(0, text.length - 1);
      await tester.enterText(field, text);
    }
    expect(seed, randomImageSeed);

    await tester.enterText(field, '77');
    expect(seed, 77);
    await tester.enterText(field, '-');
    expect(seed, 77);
    await tester.enterText(field, '-1');
    expect(seed, randomImageSeed);
  });
}
