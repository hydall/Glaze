import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_action_button.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/glaze_text_field.dart';
import '../../../shared/widgets/glaze_toast.dart';
import '../../../shared/widgets/list_controls.dart';
import '../../chat/bridge/chat_webview_environment.dart';
import '../chub_account_provider.dart';
import '../services/chub_provider.dart';
import '../services/chub_session.dart';
import '../../../shared/widgets/glaze_sheet.dart';

/// Menu entry point for the "Chub Account" item. When a key is already stored
/// it offers a log-out sheet; otherwise it opens the login sheet.
Future<void> openChubAccountSheet(BuildContext context, WidgetRef ref) async {
  if (!ref.read(chubAccountProvider).isLoggedIn) {
    await showChubLoginSheet(context);
    return;
  }
  await GlazeBottomSheet.show<void>(
    context,
    title: 'chub_login_menu'.tr(),
    items: [
      BottomSheetItem(
        label: 'chub_auth_logout'.tr(),
        icon: Icons.logout_rounded,
        isDestructive: true,
        onTap: () async {
          Navigator.of(context, rootNavigator: true).pop();
          await ref.read(chubAccountProvider.notifier).logout();
          resetChubTagCache();
        },
      ),
      BottomSheetItem(
        label: 'btn_cancel'.tr(),
        icon: Icons.close_rounded,
        onTap: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

/// Opens the Chub login sheet. The user can sign in through the site's own
/// WebView (which captures the key automatically) or paste a key by hand.
///
/// With [verifyAge] the WebView opens chub.ai's own age-verification page
/// instead, for an account chub.ai refuses content to until its age is
/// verified. That page sends a visitor who is not signed in to the login page
/// first, so a key that appears on the way is still captured — but the sheet
/// stays open until the user closes it, since verification ends on chub.ai's
/// side, not with a key.
Future<void> showChubLoginSheet(
  BuildContext context, {
  bool verifyAge = false,
}) {
  return showGlazeSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => ChubLoginSheet(verifyAge: verifyAge),
  );
}

/// Full-height sheet hosting a visible WebView on chub.ai.
///
/// Chub's API is directly reachable from Dart, so unlike JanitorAI this WebView
/// only *obtains* the key: once the site stores `URQL_TOKEN` in localStorage the
/// sheet reads it (on navigation and on a short poll, since chub.ai is a SPA)
/// and hands it to [chubAccountProvider]. From then on catalog requests carry it
/// straight from Dio. A "paste key" action switches to manual entry.
class ChubLoginSheet extends ConsumerStatefulWidget {
  final bool verifyAge;

  const ChubLoginSheet({super.key, this.verifyAge = false});

  static const _loginUrl = 'https://chub.ai/login';
  static const _verifyAgeUrl = 'https://chub.ai/verify/age';

  @override
  ConsumerState<ChubLoginSheet> createState() => _ChubLoginSheetState();
}

class _ChubLoginSheetState extends ConsumerState<ChubLoginSheet> {
  InAppWebViewController? _controller;
  Timer? _poll;
  bool _manual = false;

  /// Guard against re-entrant capture: once a key lands we close exactly once.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    // chub.ai is a SPA: a successful login can store the token without a full
    // navigation, so poll alongside the navigation callbacks.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _capture());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _capture() async {
    if (_closing || _manual) return;
    final controller = _controller;
    if (controller == null) return;
    final Object? raw;
    try {
      raw = await controller.evaluateJavascript(source: chubSessionProbeJs);
    } catch (_) {
      return;
    }
    final session = parseChubSessionProbe(raw);
    if (session == null || _closing || !mounted) return;
    if (widget.verifyAge) {
      // Verification finishes on chub.ai, not with a key: keep the page open
      // and only pick up a key that is new (the user signed in on the way).
      if (session.token == ref.read(chubAccountProvider).apiKey) return;
      await ref
          .read(chubAccountProvider.notifier)
          .setApiKey(session.token, userName: session.userName);
      resetChubTagCache();
      return;
    }
    _closing = true;
    await ref
        .read(chubAccountProvider.notifier)
        .setApiKey(session.token, userName: session.userName);
    resetChubTagCache();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final inWindow = GlazeSheetWindowScope.of(context);
    final height = inWindow
        ? double.infinity
        : MediaQuery.of(context).size.height * 0.92;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: context.cs.surface,
        borderRadius: inWindow
            ? BorderRadius.circular(16)
            : const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _Header(
            title: widget.verifyAge
                ? 'chub_verify_age_title'.tr()
                : 'chub_auth_title'.tr(),
            showManual: !widget.verifyAge,
            manual: _manual,
            onClose: () => Navigator.of(context).pop(),
            onManual: () => setState(() => _manual = true),
            onBack: () => setState(() => _manual = false),
          ),
          Expanded(
            child: _manual
                ? const SingleChildScrollView(
                    padding: EdgeInsets.only(top: 4),
                    child: _ChubKeyForm(),
                  )
                : InAppWebView(
                    initialUrlRequest: URLRequest(
                      url: WebUri(
                        widget.verifyAge
                            ? ChubLoginSheet._verifyAgeUrl
                            : ChubLoginSheet._loginUrl,
                      ),
                    ),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      cacheEnabled: true,
                      thirdPartyCookiesEnabled: true,
                      isInspectable: false,
                      useHybridComposition: true,
                      // Same cleaned-up UA as the JanitorAI login WebView:
                      // drops WebView2's `Edg/…` token Google sign-in rejects,
                      // while keeping the Chrome version CF validates.
                      userAgent: janitorWebViewUserAgent,
                    ),
                    webViewEnvironment:
                        defaultTargetPlatform == TargetPlatform.windows
                        ? chatWebViewEnvironment
                        : null,
                    // Claim drags so the WebView scrolls instead of the sheet.
                    gestureRecognizers: {
                      Factory<VerticalDragGestureRecognizer>(
                        () => VerticalDragGestureRecognizer(),
                      ),
                      Factory<HorizontalDragGestureRecognizer>(
                        () => HorizontalDragGestureRecognizer(),
                      ),
                    },
                    onWebViewCreated: (c) => _controller = c,
                    onLoadStop: (_, _) => _capture(),
                    onUpdateVisitedHistory: (_, _, _) => _capture(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final bool showManual;
  final bool manual;
  final VoidCallback onClose;
  final VoidCallback onManual;
  final VoidCallback onBack;

  const _Header({
    required this.title,
    required this.showManual,
    required this.manual,
    required this.onClose,
    required this.onManual,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(manual ? Icons.arrow_back_rounded : Icons.close_rounded),
            onPressed: manual ? onBack : onClose,
            color: context.cs.onSurface,
          ),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: context.cs.onSurface,
              ),
            ),
          ),
          if (showManual && !manual)
            GlazeActionChip(
              icon: Icons.keyboard_rounded,
              label: 'chub_login_manual'.tr(),
              tooltip: 'chub_login_manual'.tr(),
              onTap: onManual,
            ),
        ],
      ),
    );
  }
}

/// Manual Ch-Api-Key entry. Paste the key chub.ai sends in its own requests
/// (DevTools → Network → any `ro.chub.ai` request → `Ch-Api-Key` header).
class _ChubKeyForm extends ConsumerStatefulWidget {
  const _ChubKeyForm();

  @override
  ConsumerState<_ChubKeyForm> createState() => _ChubKeyFormState();
}

class _ChubKeyFormState extends ConsumerState<_ChubKeyForm> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'chub_key_error_empty'.tr());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref.read(chubAccountProvider.notifier).setApiKey(key);
    // A different key means a different tag universe and result set.
    resetChubTagCache();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    GlazeToast.show(context, 'chub_key_saved'.tr());
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'chub_login_info_desc'.tr(),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          _field(_key, 'chub_key_hint'.tr(), enabled: !_busy),
          const SizedBox(height: 16),
          GlazeActionButton(
            icon: Icons.save_rounded,
            label: 'chub_key_save'.tr(),
            tone: GlazeActionTone.primary,
            expand: true,
            busy: _busy,
            onTap: _save,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    bool enabled = true,
  }) {
    return GlazeTextField(
      controller: controller,
      enabled: enabled,
      autocorrect: false,
      enableSuggestions: false,
      hint: hint,
    );
  }
}
