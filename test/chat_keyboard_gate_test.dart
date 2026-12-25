import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/chat_keyboard_gate.dart';

void main() {
  group('ChatKeyboardGate.resolveWith', () {
    test('follows the keyboard while it is the chat\'s', () {
      final gate = ChatKeyboardGate();
      for (final h in [0.0, 120.0, 300.0, 120.0, 0.0]) {
        expect(
          gate.resolveWith(h, foreignFocus: false, composerFocused: false),
          h,
        );
      }
      gate.dispose();
    });

    test('ignores a keyboard opened by a sheet, through its fall', () {
      final gate = ChatKeyboardGate();
      gate.resolveWith(0, foreignFocus: false, composerFocused: false);
      // A field in the sheet takes the focus; its keyboard rises.
      for (final h in [80.0, 200.0, 300.0]) {
        expect(
          gate.resolveWith(h, foreignFocus: true, composerFocused: false),
          0,
        );
      }
      // The sheet closes: focus is back in the chat, the keyboard falls.
      for (final h in [250.0, 100.0]) {
        expect(
          gate.resolveWith(h, foreignFocus: false, composerFocused: false),
          0,
        );
      }
      expect(gate.holding, isTrue);
      expect(
        gate.resolveWith(0, foreignFocus: false, composerFocused: false),
        0,
      );
      expect(gate.holding, isFalse);
      expect(
        gate.resolveWith(150, foreignFocus: false, composerFocused: false),
        150,
      );
      gate.dispose();
    });

    test('lets go at once when the composer takes the focus', () {
      final gate = ChatKeyboardGate();
      gate.resolveWith(0, foreignFocus: false, composerFocused: false);
      gate.resolveWith(300, foreignFocus: true, composerFocused: false);
      expect(
        gate.resolveWith(300, foreignFocus: false, composerFocused: true),
        300,
      );
      expect(gate.holding, isFalse);
      gate.dispose();
    });

    test(
      'holds the chat\'s own height when a sheet takes an open keyboard',
      () {
        final gate = ChatKeyboardGate();
        gate.resolveWith(300, foreignFocus: false, composerFocused: true);
        expect(
          gate.resolveWith(280, foreignFocus: true, composerFocused: false),
          300,
        );
        // Keyboard closes with the sheet: the chat follows it down.
        expect(
          gate.resolveWith(200, foreignFocus: false, composerFocused: false),
          200,
        );
        gate.dispose();
      },
    );

    test('drops the held height when the keyboard closes under a sheet', () {
      final gate = ChatKeyboardGate();
      gate.resolveWith(300, foreignFocus: false, composerFocused: true);
      expect(
        gate.resolveWith(300, foreignFocus: true, composerFocused: false),
        300,
      );
      // Closed while the sheet is still open. The sheet closing later changes
      // no inset, so this is the last call the gate gets.
      expect(
        gate.resolveWith(0, foreignFocus: true, composerFocused: false),
        0,
      );
      // A keyboard the sheet opens again still does not move the chat.
      expect(
        gate.resolveWith(300, foreignFocus: true, composerFocused: false),
        0,
      );
      gate.dispose();
    });
  });

  testWidgets('focus in a route over the chat is foreign; inside is not', (
    tester,
  ) async {
    final gate = ChatKeyboardGate();
    final inside = FocusNode();
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: Scaffold(
          body: Focus(
            focusNode: gate.focusNode,
            child: TextField(focusNode: inside),
          ),
        ),
      ),
    );

    // Nothing focused yet, or only an enclosing scope: not foreign.
    expect(gate.isForeignFocus(FocusManager.instance.primaryFocus), isFalse);

    inside.requestFocus();
    await tester.pump();
    expect(gate.isForeignFocus(FocusManager.instance.primaryFocus), isFalse);

    final sheetField = FocusNode();
    unawaited(
      showModalBottomSheet<void>(
        context: navKey.currentContext!,
        builder: (_) => TextField(focusNode: sheetField, autofocus: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(sheetField.hasPrimaryFocus, isTrue);
    expect(gate.isForeignFocus(FocusManager.instance.primaryFocus), isTrue);

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(gate.isForeignFocus(FocusManager.instance.primaryFocus), isFalse);

    gate.dispose();
    inside.dispose();
    sheetField.dispose();
  });
}
