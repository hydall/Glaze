import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../bridge/chat_webview_settings.dart';

/// Keeps the chat's page out of the way of a sheet, dialog or menu over it.
///
/// On iOS the web view lies under what Flutter draws on top of it and still
/// gets the touches first. Its own gestures then sometimes swallowed them: a
/// sheet followed the finger, but its buttons did nothing until the chat was
/// opened again. The page also kept its keyboard up under the sheet. So while
/// a popup is open the web view takes no touches and has no focus.
class ChatWebViewPopupShield {
  ChatWebViewPopupShield(this._popupOpen) {
    _popupOpen.addListener(_apply);
  }

  /// The focused field sits in shadow roots, where `activeElement` of the
  /// document stops at the host.
  static const _blurJs =
      '(() => { let el = document.activeElement;'
      ' while (el?.shadowRoot?.activeElement) el = el.shadowRoot.activeElement;'
      ' el?.blur?.(); })();';

  final ValueListenable<bool> _popupOpen;
  InAppWebViewController? _controller;

  /// Takes over a web view that has just been put on screen. One is shared by
  /// all chats and may come from a chat that was left with a popup open.
  void attach(InAppWebViewController controller) {
    _controller = controller;
    _apply();
  }

  void dispose() {
    _popupOpen.removeListener(_apply);
    _controller = null;
  }

  void _apply() {
    final controller = _controller;
    if (controller != null) unawaited(_push(controller, _popupOpen.value));
  }

  static Future<void> _push(
    InAppWebViewController controller,
    bool shielded,
  ) async {
    try {
      await controller.setSettings(
        settings: chatWebViewInAppSettings()
          ..isUserInteractionEnabled = !shielded,
      );
      if (!shielded) return;
      await controller.evaluateJavascript(source: _blurJs);
      await controller.clearFocus();
    } catch (e) {
      debugPrint('[ChatWebView] popup shield failed: $e');
    }
  }
}
