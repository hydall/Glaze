import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/generation_notification_service.dart';
import '../../../core/services/usage_stats_ledger.dart';
import '../../../core/state/shared_prefs_provider.dart';
import '../../extensions/services/periodic_trigger_scheduler.dart';
import '../chat_provider.dart';
import '../unread_sessions_provider.dart';

/// How often time spent in an open chat is written to `SharedPreferences`
/// while the chat stays open and on screen.
///
/// The counter only writes on this cadence and when counting stops, never on
/// focus changes: on Windows, clicking into or out of the chat WebView2
/// bounces Flutter between `inactive` and `resumed`, and
/// `shared_preferences_windows` rewrites the whole `shared_preferences.json`
/// synchronously on the UI thread on every `set*` call. The periodic write
/// also bounds what is lost when the window is closed, which on Windows
/// reaches Dart through no lifecycle state at all.
const Duration kChatTimeFlushInterval = Duration(seconds: 30);

/// Tracks the open chat: keeps the notification service's active context in
/// step with it, and counts the time it is open into `chat_time_<charId>`.
///
/// Time counts for as long as the chat is open and the app is on screen.
/// `inactive` does not stop it: that is focus moving (into the WebView, to
/// another window, a system overlay), and the chat is still in front of the
/// user. Only `hidden`, `paused` and `detached` — the app off screen — stop
/// the clock, and `resumed` or `inactive` start it again.
class SessionLifecycleTracker extends ConsumerStatefulWidget {
  final String charId;
  final Widget child;

  @visibleForTesting
  final DateTime Function() clock;

  @visibleForTesting
  final Duration flushInterval;

  const SessionLifecycleTracker({
    super.key,
    required this.charId,
    required this.child,
    this.clock = DateTime.now,
    this.flushInterval = kChatTimeFlushInterval,
  });

  @override
  ConsumerState<SessionLifecycleTracker> createState() =>
      _SessionLifecycleTrackerState();
}

class _SessionLifecycleTrackerState
    extends ConsumerState<SessionLifecycleTracker>
    with WidgetsBindingObserver {
  /// Start of the stretch being counted now; null while the clock is stopped.
  DateTime? _countingSince;

  /// Counted time not yet written. Kept as a [Duration] so the fractions of a
  /// second left over by each write are carried, not dropped.
  Duration _pending = Duration.zero;

  Timer? _flushTimer;
  late final Future<SharedPreferences> _prefsFuture;
  Future<void> _writeChain = Future<void>.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefsFuture = ref.read(sharedPreferencesProvider.future);
    if (_isOnScreen(WidgetsBinding.instance.lifecycleState)) _startCounting();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveContext());
  }

  @override
  void didUpdateWidget(covariant SessionLifecycleTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.charId != widget.charId) {
      // The time so far belongs to the character that was open.
      _flush(oldWidget.charId);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveContext());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GenerationNotificationService.instance.setActiveContext(null, null);
    _stopCounting();
    _flush(widget.charId);
    super.dispose();
  }

  void _syncActiveContext() {
    if (!mounted) return;
    final session = ref.read(chatProvider(widget.charId)).value?.session;
    GenerationNotificationService.instance.setActiveContext(
      widget.charId,
      session?.id,
    );
    ref.read(periodicTriggerSchedulerProvider);
    // Opening / focusing a session clears its unread dot in the chat list.
    final sessionId = session?.id;
    if (sessionId != null) {
      ref.read(unreadSessionsProvider.notifier).markRead(sessionId);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _startCounting();
        // `isActiveSession` is false while the app is backgrounded, so a reply
        // that landed then was flagged unread even though this chat stayed open.
        // Coming back to it is reading it — clear the dot (and restore the active
        // context, which suppresses redundant notifications).
        _syncActiveContext();
        // `setActiveContext` only dismisses the character's notification when the
        // context actually changes, and coming back to the same chat does not
        // change it — clear it here so a reply the user has now read does not sit
        // in the shade. Not folded into `_syncActiveContext`: that runs on every
        // chatProvider emission, which during streaming is every chunk.
        unawaited(
          GenerationNotificationService.instance.clearMessageNotifications(
            widget.charId,
          ),
        );
      case AppLifecycleState.inactive:
        // Focus moved; the chat is still on screen. Coming back from the
        // background passes through here too, so start the clock if stopped.
        _startCounting();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _stopCounting();
        _flush(widget.charId);
    }
  }

  static bool _isOnScreen(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  void _startCounting() {
    if (_countingSince != null) return;
    _countingSince = widget.clock();
    _flushTimer = Timer.periodic(widget.flushInterval, (_) {
      _flush(widget.charId);
    });
  }

  void _stopCounting() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _collectElapsed();
    _countingSince = null;
  }

  /// Moves the time since [_countingSince] into [_pending], leaving the clock
  /// running from now if it was running.
  void _collectElapsed() {
    final since = _countingSince;
    if (since == null) return;
    final now = widget.clock();
    final elapsed = now.difference(since);
    if (elapsed > Duration.zero) _pending += elapsed;
    _countingSince = now;
  }

  /// Writes the whole seconds counted so far to [charId]'s total; the
  /// fraction of a second left over stays pending.
  void _flush(String charId) {
    _collectElapsed();
    final seconds = _pending.inSeconds;
    if (seconds <= 0) return;
    final written = Duration(seconds: seconds);
    _pending -= written;
    _writeChain = _writeChain.then((_) async {
      try {
        final prefs = await _prefsFuture;
        final key = '${UsageStatsLedger.chatTimePrefix}$charId';
        final prev = prefs.getInt(key) ?? 0;
        await prefs.setInt(key, prev + seconds);
      } catch (_) {
        // Keep the time for the next write if this chat is still the one open.
        if (mounted && widget.charId == charId) _pending += written;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(chatProvider(widget.charId), (_, _) => _syncActiveContext());
    return widget.child;
  }
}
