import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Takes down a keyboard iOS leaves on screen after its text field is gone.
///
/// Flutter hides the keyboard when a field loses focus, but iOS sometimes
/// keeps it up — over the sheet that opened, on the next screen, even after
/// the app was left and opened again — with nothing left for it to type into.
/// A moment after no text field has the focus, the host is asked to put away
/// a keyboard that is still up. It leaves alone one that a web page's own
/// field is using (`StuckKeyboard.swift`).
class StuckKeyboardGuard with WidgetsBindingObserver {
  static const _channel = MethodChannel('app.glaze.flutter/keyboard');

  /// Long enough for the keyboard to go by itself, or for the next field to
  /// take it over.
  static const _grace = Duration(milliseconds: 400);

  Timer? _timer;
  bool _wasTyping = false;
  bool _attached = false;

  void attach() {
    if (_attached || kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _attached = true;
    FocusManager.instance.addListener(_onFocusChange);
    WidgetsBinding.instance.addObserver(this);
  }

  void dispose() {
    _timer?.cancel();
    if (!_attached) return;
    _attached = false;
    FocusManager.instance.removeListener(_onFocusChange);
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  void _onFocusChange() {
    final typing = _typing;
    if (_wasTyping && !typing) _schedule();
    _wasTyping = typing;
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(_grace, () {
      if (!_typing) unawaited(_dismiss());
    });
  }

  static bool get _typing =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>() !=
      null;

  static Future<void> _dismiss() async {
    try {
      await _channel.invokeMethod<void>('dismissStuck');
    } on PlatformException catch (e) {
      debugPrint('[keyboard] dismissing a stuck keyboard failed: $e');
    } on MissingPluginException {
      // Host side not wired.
    }
  }
}
