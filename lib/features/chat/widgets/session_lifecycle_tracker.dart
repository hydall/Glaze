import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/generation_notification_service.dart';
import '../../../core/state/shared_prefs_provider.dart';
import '../../extensions/services/periodic_trigger_scheduler.dart';
import '../chat_provider.dart';
import '../unread_sessions_provider.dart';

/// How long the app must stay `inactive` before accumulated chat time is
/// flushed to `SharedPreferences`.
///
/// On Windows, clicking into or out of the chat WebView2 bounces Flutter
/// between `inactive` and `resumed`, and `shared_preferences_windows`
/// re-encodes and writes the entire `shared_preferences.json` synchronously on
/// the UI thread on every `set*` call. Debouncing `inactive` keeps focus
/// bounces off disk while `paused`, `hidden`, `detached`, character switches,
/// and `dispose` still flush immediately.
const Duration kInactiveChatTimeFlushDelay = Duration(seconds: 30);

class SessionLifecycleTracker extends ConsumerStatefulWidget {
  final String charId;
  final Widget child;

  @visibleForTesting
  final DateTime Function() clock;

  @visibleForTesting
  final Duration inactiveFlushDelay;

  const SessionLifecycleTracker({
    super.key,
    required this.charId,
    required this.child,
    this.clock = DateTime.now,
    this.inactiveFlushDelay = kInactiveChatTimeFlushDelay,
  });

  @override
  ConsumerState<SessionLifecycleTracker> createState() =>
      _SessionLifecycleTrackerState();
}

class _SessionLifecycleTrackerState
    extends ConsumerState<SessionLifecycleTracker>
    with WidgetsBindingObserver {
  DateTime? _enteredAt;
  int _pendingSeconds = 0;
  Timer? _inactiveFlushTimer;
  late final Future<SharedPreferences> _prefsFuture;
  Future<void> _writeChain = Future<void>.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enteredAt = widget.clock();
    _prefsFuture = ref.read(sharedPreferencesProvider.future);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveContext());
  }

  @override
  void didUpdateWidget(covariant SessionLifecycleTracker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.charId != widget.charId) {
      _flushNow(oldWidget.charId);
      _enteredAt = widget.clock();
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveContext());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    GenerationNotificationService.instance.setActiveContext(null, null);
    _flushNow(widget.charId);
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
        _cancelInactiveFlush();
        _enteredAt ??= widget.clock();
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
        _accumulateElapsed();
        if (_pendingSeconds > 0 && _inactiveFlushTimer == null) {
          final targetCharId = widget.charId;
          _inactiveFlushTimer = Timer(widget.inactiveFlushDelay, () {
            _inactiveFlushTimer = null;
            _flushPending(charId: targetCharId);
          });
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _flushNow(widget.charId);
    }
  }

  void _cancelInactiveFlush() {
    _inactiveFlushTimer?.cancel();
    _inactiveFlushTimer = null;
  }

  void _flushNow(String charId) {
    _cancelInactiveFlush();
    _accumulateElapsed();
    _flushPending(charId: charId);
  }

  void _accumulateElapsed() {
    final entered = _enteredAt;
    if (entered == null) return;
    final elapsed = widget.clock().difference(entered).inSeconds;
    _enteredAt = null;
    if (elapsed > 0) {
      _pendingSeconds += elapsed;
    }
  }

  void _flushPending({required String charId}) {
    final delta = _pendingSeconds;
    if (delta <= 0) return;
    _pendingSeconds = 0;
    _writeChain = _writeChain.then((_) async {
      try {
        final prefs = await _prefsFuture;
        final key = 'chat_time_$charId';
        final prev = prefs.getInt(key) ?? 0;
        await prefs.setInt(key, prev + delta);
      } catch (_) {
        if (mounted && widget.charId == charId) {
          _pendingSeconds += delta;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(chatProvider(widget.charId), (_, _) => _syncActiveContext());
    return widget.child;
  }
}
