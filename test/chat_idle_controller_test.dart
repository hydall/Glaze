import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/chat/controllers/chat_idle_controller.dart';

// Timers run on the widget tester's fake clock: `tester.pump(duration)`
// advances it.
void main() {
  group('ChatIdleController', () {
    late List<bool> changes;
    late bool blocked;

    ChatIdleController make() =>
        ChatIdleController(onChanged: changes.add, isBlocked: () => blocked);

    setUp(() {
      changes = [];
      blocked = false;
    });

    testWidgets('goes idle after the timeout and wakes on input', (
      tester,
    ) async {
      final c = make()..configure(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 29));
      expect(c.idle, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(c.idle, isTrue);
      c.activity();
      expect(c.idle, isFalse);
      expect(changes, [true, false]);
      c.dispose();
    });

    testWidgets('input restarts the timer', (tester) async {
      final c = make()..configure(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 8));
      c.activity();
      await tester.pump(const Duration(seconds: 8));
      expect(c.idle, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(c.idle, isTrue);
      c.dispose();
    });

    testWidgets('a busy reader keeps the chat awake; the timer starts over', (
      tester,
    ) async {
      blocked = true;
      final c = make()..configure(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 25));
      expect(c.idle, isFalse);
      blocked = false;
      await tester.pump(const Duration(seconds: 5));
      expect(c.idle, isTrue);
      c.dispose();
    });

    testWidgets('zero turns it off and wakes an idle chat', (tester) async {
      final c = make()..configure(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
      expect(c.idle, isTrue);
      c.configure(Duration.zero);
      expect(c.idle, isFalse);
      await tester.pump(const Duration(minutes: 5));
      expect(c.idle, isFalse);
      expect(changes, [true, false]);
      c.dispose();
    });

    testWidgets('off by default: nothing fires without a timeout', (
      tester,
    ) async {
      final c = make();
      c.activity();
      await tester.pump(const Duration(hours: 1));
      expect(c.idle, isFalse);
      expect(changes, isEmpty);
      c.dispose();
    });
  });
}
