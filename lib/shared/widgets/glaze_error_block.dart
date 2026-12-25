import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/error_format.dart';
import '../theme/app_layout.dart';
import '../theme/theme_widgets/theme_element.dart';
import '../theme/ui_scale.dart';

/// Inline error box mirroring the chat's `.error-window` (see
/// `assets/chat_webview/styles.css`): red-bordered card, a header strip with an
/// `ERROR` label and a copy button, and the message in monospace below.
///
/// Use it where a failed action stays on screen — a sheet's action bar, a form
/// — instead of a toast or dialog that hides the text again.
class GlazeErrorBlock extends StatelessWidget {
  /// Already-formatted message. Callers holding a raw exception should use
  /// [GlazeErrorBlock.fromError] so the text matches the chat's wording.
  final String message;

  /// Header label. When null, the localized generic `ERROR` label is used.
  final String? label;

  const GlazeErrorBlock({super.key, required this.message, this.label});

  /// Formats [error] with the shared [formatError] — the same helper the chat
  /// uses when it writes a failed generation into a message bubble.
  GlazeErrorBlock.fromError(Object error, {super.key, this.label})
    : message = formatError(error);

  static const _accent = Color(0xFFFF3B30);
  static const _text = Color(0xFFFFB3B3);

  @override
  Widget build(BuildContext context) => ThemeElement(
    name: 'error',
    classic: _classic,
    data: () => {
      'label': label ?? 'error_source_generic'.tr(),
      'message': message,
    },
    on: () => {
      'copy': (_) => Clipboard.setData(ClipboardData(text: message)),
    },
  );

  Widget _classic(BuildContext context) {
    if (GlazeAppLayout.of(context).errors == AppErrorStyle.calm) {
      return _buildCalm(context);
    }
    return Container(
      decoration: BoxDecoration(
        color: _accent.withValues(alpha: 0.1),
        border: Border.all(color: _accent),
        borderRadius: context.glazeBorderRadius(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            color: _accent.withValues(alpha: 0.2),
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label ?? 'error_source_generic'.tr(),
                    style: const TextStyle(
                      color: _accent,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                InkWell(
                  mouseCursor: SystemMouseCursors.click,
                  borderRadius: context.glazeBorderRadius(4),
                  onTap: () => Clipboard.setData(ClipboardData(text: message)),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.copy, size: 14, color: _accent),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SelectableText(
              message,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.4,
                color: _text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The calm card: the theme's error colour, an icon and a sentence-case
  /// title instead of the red `ERROR` strip.
  Widget _buildCalm(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = label ?? 'error_source_generic'.tr();
    return Container(
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.08),
        border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
        borderRadius: context.glazeBorderRadius(12),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _sentenceCase(title),
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: MaterialLocalizations.of(context).copyButtonLabel,
                color: scheme.onSurfaceVariant,
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: message)),
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: SelectableText(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `ERROR` → `Error`; a label already in mixed case is left alone.
  static String _sentenceCase(String text) {
    if (text.isEmpty || text != text.toUpperCase()) return text;
    final lower = text.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }
}
