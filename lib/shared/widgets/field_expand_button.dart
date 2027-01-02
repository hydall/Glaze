import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'fullscreen_editor.dart';

/// The glyph that opens a field's text in the [FullscreenEditorScreen].
///
/// Edits are mirrored into [controller] as they are typed and reported through
/// [onChanged], exactly as if they were typed into the field itself.
class FieldExpandButton extends StatefulWidget {
  /// Heads the full-screen editor; normally the field's label.
  final String title;
  final TextEditingController controller;
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;

  /// The field holds one line: the editor wraps it but accepts no line breaks.
  final bool singleLine;

  /// Replaces the built-in editor with the caller's own.
  final VoidCallback? onExpand;

  /// Space around the glyph that also answers the tap.
  final EdgeInsetsGeometry padding;

  const FieldExpandButton({
    super.key,
    required this.title,
    required this.controller,
    this.hintText,
    this.onChanged,
    this.inputFormatters,
    this.singleLine = false,
    this.onExpand,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<FieldExpandButton> createState() => _FieldExpandButtonState();
}

class _FieldExpandButtonState extends State<FieldExpandButton>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  // The keyboard of the editor above can scroll the field out of its list,
  // which would dispose the controller the edits are written to.
  @override
  bool get wantKeepAlive => _open;

  Future<void> _expand() async {
    final custom = widget.onExpand;
    if (custom != null) {
      custom();
      return;
    }
    if (_open) return;
    final controller = widget.controller;
    _open = true;
    updateKeepAlive();
    await FullscreenEditorScreen.show(
      context,
      title: widget.title,
      initialValue: controller.text,
      hintText: widget.hintText,
      inputFormatters: widget.inputFormatters,
      singleLine: widget.singleLine,
      onChanged: (value) {
        // The form may have moved on to another item under the editor.
        if (!mounted || !identical(widget.controller, controller)) return;
        controller.text = value;
        widget.onChanged?.call(value);
      },
    );
    _open = false;
    if (mounted) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Tooltip(
      message: 'guide_chat_fullscreen_title'.tr(),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _expand,
          child: Padding(
            padding: widget.padding,
            child: Icon(
              Icons.open_in_full,
              size: 16,
              color: context.cs.primary,
            ),
          ),
        ),
      ),
    );
  }
}
