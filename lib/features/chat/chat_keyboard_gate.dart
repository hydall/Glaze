import 'package:flutter/widgets.dart';

/// Decides which keyboard height the chat lays itself out for.
///
/// The chat reads the keyboard from `MediaQuery.viewInsets`, which reports
/// the keyboard whoever opened it. Typing into a sheet or dialog over the
/// chat then lifted the composer and scrolled the message list under the
/// sheet, and the list was left somewhere else once the sheet closed. The
/// gate keeps the chat at the height it had while the keyboard belongs to
/// something outside it.
///
/// The keyboard is someone else's while the primary focus is neither inside
/// the chat (its [focusNode] subtree, which holds the WebView with the
/// composer and the inline message editor) nor one of the chat's enclosing
/// scopes (route, shell, navigator), and the composer is not focused. On the
/// way back — the sheet closes and its keyboard falls — the held height stays
/// until the real one drops to it, so the falling keyboard of the sheet does
/// not move the chat either.
class ChatKeyboardGate {
  ChatKeyboardGate();

  /// Wraps the chat screen; its subtree is what counts as "inside the chat".
  final FocusNode focusNode = FocusNode(
    debugLabel: 'ChatKeyboardGate',
    canRequestFocus: false,
    skipTraversal: true,
  );

  double _ownHeight = 0;
  double? _held;

  /// Whether the chat is currently ignoring the keyboard.
  bool get holding => _held != null;

  /// The keyboard height the chat should use, given the real one.
  double resolve(double keyboardHeight, {required bool composerFocused}) {
    final foreign =
        !composerFocused && isForeignFocus(FocusManager.instance.primaryFocus);
    return resolveWith(
      keyboardHeight,
      foreignFocus: foreign,
      composerFocused: composerFocused,
    );
  }

  /// [resolve] with the focus decision made by the caller.
  @visibleForTesting
  double resolveWith(
    double keyboardHeight, {
    required bool foreignFocus,
    required bool composerFocused,
  }) {
    final held = _held;
    if (foreignFocus) {
      return _held ??= _ownHeight;
    }
    if (held != null) {
      if (composerFocused || keyboardHeight <= held) {
        _held = null;
      } else {
        return held;
      }
    }
    _ownHeight = keyboardHeight;
    return keyboardHeight;
  }

  /// Whether [primary] sits outside the chat and is not one of the scopes
  /// that enclose it.
  @visibleForTesting
  bool isForeignFocus(FocusNode? primary) {
    if (primary == null) return false;
    if (primary == focusNode || focusNode.hasFocus) return false;
    if (focusNode.ancestors.contains(primary)) return false;
    // Not attached yet: nothing to compare against.
    if (focusNode.context == null) return false;
    return true;
  }

  void dispose() => focusNode.dispose();
}
