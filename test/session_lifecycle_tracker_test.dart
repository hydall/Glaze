import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:glaze_flutter/core/state/shared_prefs_provider.dart';
import 'package:glaze_flutter/features/chat/chat_provider.dart';
import 'package:glaze_flutter/features/chat/chat_state.dart';
import 'package:glaze_flutter/features/chat/widgets/session_lifecycle_tracker.dart';
import 'package:glaze_flutter/features/extensions/services/periodic_trigger_scheduler.dart';

class _StubChatNotifier extends ChatNotifier {
  _StubChatNotifier(super.arg);

  @override
  Future<ChatState> build() async => const ChatState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildTrackerScope({
    Key? scopeKey,
    required SharedPreferences prefs,
    required String charId,
    required DateTime Function() clock,
    Duration flushInterval = kChatTimeFlushInterval,
  }) {
    return ProviderScope(
      key: scopeKey,
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) async => prefs),
        chatProvider.overrideWith2(_StubChatNotifier.new),
        periodicTriggerSchedulerProvider.overrideWith(
          (ref) => PeriodicTriggerScheduler(ref),
        ),
      ],
      child: MaterialApp(
        home: SessionLifecycleTracker(
          charId: charId,
          clock: clock,
          flushInterval: flushInterval,
          child: const SizedBox.shrink(),
        ),
      ),
    );
  }

  Future<SharedPreferences> pumpTracker(
    WidgetTester tester, {
    required String charId,
    required DateTime Function() clock,
    Duration flushInterval = kChatTimeFlushInterval,
    Map<String, Object> initialPrefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      buildTrackerScope(
        prefs: prefs,
        charId: charId,
        clock: clock,
        flushInterval: flushInterval,
      ),
    );
    await tester.pump();
    return prefs;
  }

  testWidgets(
    'inactive/resumed focus bounces neither write nor stop the clock',
    (tester) async {
      var now = DateTime(2026, 12, 10, 0, 0, 0);
      final prefs = await pumpTracker(
        tester,
        charId: 'char_1',
        clock: () => now,
      );

      // Windows WebView2 focus bounces: the chat stays open the whole time.
      now = now.add(const Duration(seconds: 5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 1));
      now = now.add(const Duration(seconds: 7));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(prefs.getInt('chat_time_char_1'), isNull);

      now = now.add(const Duration(seconds: 4));
      // Leaving the chat writes all 5 + 7 + 4 = 16 seconds at once, the time
      // spent `inactive` included.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(prefs.getInt('chat_time_char_1'), 16);
    },
  );

  testWidgets('an open chat writes its time every flush interval', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 10, 0, 0, 0);
    final prefs = await pumpTracker(
      tester,
      charId: 'char_2',
      clock: () => now,
      initialPrefs: {'chat_time_char_2': 10},
    );

    now = now.add(const Duration(seconds: 12));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 29));
    expect(prefs.getInt('chat_time_char_2'), 10);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(prefs.getInt('chat_time_char_2'), 22);

    now = now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(prefs.getInt('chat_time_char_2'), 42);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('fractions of a second carry over between writes', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 10, 0, 0, 0);
    final prefs = await pumpTracker(
      tester,
      charId: 'char_f',
      clock: () => now,
    );

    now = now.add(const Duration(milliseconds: 1500));
    await tester.pump(kChatTimeFlushInterval);
    await tester.pump();
    expect(prefs.getInt('chat_time_char_f'), 1);

    now = now.add(const Duration(milliseconds: 1500));
    await tester.pump(kChatTimeFlushInterval);
    await tester.pump();
    expect(prefs.getInt('chat_time_char_f'), 3);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('going to the background writes and stops the clock', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 10, 0, 0, 0);
    final prefs = await pumpTracker(
      tester,
      charId: 'char_3',
      clock: () => now,
    );

    now = now.add(const Duration(seconds: 9));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(prefs.getInt('chat_time_char_3'), 9);

    // Time in the background does not count, and nothing more is written.
    now = now.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 60));
    expect(prefs.getInt('chat_time_char_3'), 9);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    now = now.add(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(prefs.getInt('chat_time_char_3'), 12);
  });

  testWidgets('switching charId flushes previous character time first', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 10, 0, 0, 0);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final scopeKey = GlobalKey();
    await tester.pumpWidget(
      buildTrackerScope(
        scopeKey: scopeKey,
        prefs: prefs,
        charId: 'char_a',
        clock: () => now,
      ),
    );
    await tester.pump();

    now = now.add(const Duration(seconds: 8));
    await tester.pumpWidget(
      buildTrackerScope(
        scopeKey: scopeKey,
        prefs: prefs,
        charId: 'char_b',
        clock: () => now,
      ),
    );
    await tester.pump();
    expect(prefs.getInt('chat_time_char_a'), 8);
    expect(prefs.getInt('chat_time_char_b'), isNull);

    now = now.add(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(prefs.getInt('chat_time_char_b'), 6);
  });
}
