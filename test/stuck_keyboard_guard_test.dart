import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/platform/stuck_keyboard_guard.dart';

void main() {
  const channel = MethodChannel('app.glaze.flutter/keyboard');
  late List<String> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
  });

  Future<(FocusNode, FocusNode)> pumpFields(WidgetTester tester) async {
    final a = FocusNode(), b = FocusNode();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    final guard = StuckKeyboardGuard()..attach();
    addTearDown(guard.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextField(focusNode: a),
              TextField(focusNode: b),
            ],
          ),
        ),
      ),
    );
    return (a, b);
  }

  testWidgets(
    'the keyboard is put away once no field is in use',
    (tester) async {
      final (a, b) = await pumpFields(tester);
      a.requestFocus();
      await tester.pump(const Duration(seconds: 1));
      b.requestFocus();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, isEmpty, reason: 'one field handed it to the other');

      b.unfocus();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['dismissStuck']);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'other platforms are left alone',
    (tester) async {
      final (a, _) = await pumpFields(tester);
      a.requestFocus();
      await tester.pump(const Duration(seconds: 1));
      a.unfocus();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
