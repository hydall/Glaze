import 'dart:async';

/// The chat's idle screen timer (Settings → Chat → "Idle screen").
///
/// After [timeout] with no input the chat goes idle: the page fades out
/// everything but the message being generated, the chrome fades with it and
/// the background loses its blur and dim. The next input wakes it. What
/// "idle" looks like is the host's business ([onChanged]); this only decides
/// when.
///
/// Input is reported through [activity] — the page's own reports
/// (`onUserActivity`) and the pointer events Flutter sees over the chat. When
/// the timer runs out while [isBlocked] says the reader is busy (typing,
/// drawer open, a sheet over the chat), it starts over instead of firing.
class ChatIdleController {
  ChatIdleController({required this.onChanged, required this.isBlocked});

  /// Called on every change of [idle].
  final void Function(bool idle) onChanged;

  /// Whether the chat must stay awake right now.
  final bool Function() isBlocked;

  Duration? _timeout;
  Timer? _timer;
  bool _idle = false;
  bool _disposed = false;

  bool get idle => _idle;

  /// The delay before the idle screen; null or zero turns it off (and wakes
  /// the chat if it is idle).
  void configure(Duration? timeout) {
    final next = timeout == null || timeout <= Duration.zero ? null : timeout;
    if (next == _timeout) return;
    _timeout = next;
    if (next == null) {
      _timer?.cancel();
      _timer = null;
      _set(false);
      return;
    }
    _restart();
  }

  /// The reader did something: wakes the chat and starts the timer over.
  void activity() {
    if (_disposed) return;
    _set(false);
    _restart();
  }

  /// Wakes the chat without counting as input — for state changes such as a
  /// session switch.
  void wake() => activity();

  void _restart() {
    _timer?.cancel();
    final timeout = _timeout;
    if (timeout == null || _disposed) {
      _timer = null;
      return;
    }
    _timer = Timer(timeout, _fire);
  }

  void _fire() {
    _timer = null;
    if (_disposed) return;
    if (isBlocked()) {
      _restart();
      return;
    }
    _set(true);
  }

  void _set(bool idle) {
    if (_idle == idle) return;
    _idle = idle;
    onChanged(idle);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
