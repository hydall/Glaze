import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/llm/tokenizer.dart';
import '../../../core/models/preset.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_switch.dart';

IconData presetBlockRoleIcon(String role) {
  return switch (role) {
    'user' => Icons.person_outline,
    'assistant' => Icons.smart_toy_outlined,
    _ => Icons.storage_outlined,
  };
}

class PresetBlockRow extends StatelessWidget {
  final PresetBlock block;
  final int index;
  final bool isLast;
  final VoidCallback onEdit;

  /// Null renders a spacer instead of the switch — used by the folder's own
  /// header prompt row, whose enabled state is the folder's switch.
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onStash;
  final bool draggable;

  /// Extra left inset for rows nested inside a folder.
  final double indent;

  /// Block id handed to the folder drop targets. Non-null makes the role icon
  /// a long-press drag handle for moving the block in or out of a folder.
  final String? moveDragData;

  /// Replaces the switch entirely — a pick-one folder passes its radio glyph.
  final Widget? trailing;

  /// Long press (or right click) on the row's name: the row's action menu.
  final VoidCallback? onMenu;

  const PresetBlockRow({
    super.key,
    required this.block,
    required this.index,
    required this.isLast,
    required this.onEdit,
    this.onToggle,
    this.onStash,
    this.draggable = true,
    this.indent = 0,
    this.moveDragData,
    this.trailing,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: const Color(0x33808080),
            width: isLast ? 0 : 1,
          ),
        ),
      ),
      child: Opacity(
        opacity: block.enabled ? 1.0 : 0.5,
        child: Row(
          children: [
            if (draggable)
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  width: 30,
                  height: 44,
                  child: Center(
                    child: Text(
                      '≡',
                      style: TextStyle(
                        fontSize: 20,
                        color: context.cs.onSurfaceVariant.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              SizedBox(width: 30.0 + indent, height: 44),
            _moveHandle(
              context,
              Icon(
                presetBlockRoleIcon(block.role),
                size: 16,
                color: context.cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(width: 8),
            if (block.isStatic) ...[
              _systemBadge(context),
              const SizedBox(width: 8),
            ] else if (block.appendToLastMessage) ...[
              _appendBadge(context),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: onMenu,
                onSecondaryTap: onMenu,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: block.name,
                            children: [
                              if (block.content.contains('{{setvar::'))
                                _macroBadge('set', context.cs.primary),
                              if (block.content.contains('{{getvar::'))
                                _macroBadge('get', _kGetvarGreen),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: context.cs.onSurface,
                          ),
                        ),
                      ),
                      if (block.content.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${estimateTokens(block.content)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Author's Note and Summary are static blocks but stay editable:
            // tapping opens an editor for their per-preset settings, with the
            // session-scoped content shown/linked.
            if (!block.isStatic ||
                block.id == 'authors_note' ||
                block.id == 'summary')
              SizedBox(
                width: 36,
                height: 44,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    mouseCursor: SystemMouseCursors.click,
                    onTap: onEdit,
                    child: Icon(
                      Icons.edit_outlined,
                      size: 20,
                      color: context.cs.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              const SizedBox(width: 36),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child:
                  trailing ??
                  (onToggle == null
                      ? const SizedBox(width: 40, height: 44)
                      : Transform.scale(
                          scale: 0.8,
                          alignment: Alignment.centerRight,
                          child: GlazeSwitch(
                            value: block.enabled,
                            onChanged: onToggle,
                          ),
                        )),
            ),
          ],
        ),
      ),
    );
  }

  /// Makes [child] a long-press drag handle carrying the block's id, so the
  /// folder rows can accept it as a drop.
  Widget _moveHandle(BuildContext context, Widget child) {
    final data = moveDragData;
    if (data == null) return child;
    return LongPressDraggable<String>(
      data: data,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: context.cs.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.cs.primary),
          ),
          child: Text(
            block.name,
            style: TextStyle(color: context.cs.onSurface),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.25, child: child),
      child: Tooltip(message: 'studio_move_block'.tr(), child: child),
    );
  }
}

const Color _kGetvarGreen = Color(0xFF4CAF50);

/// Inline SET/GET chip after the block name, flagging blocks that write or
/// read session variables via `{{setvar::}}` / `{{getvar::}}`.
InlineSpan _macroBadge(String label, Color color) {
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Container(
      margin: const EdgeInsets.only(left: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1,
        ),
      ),
    ),
  );
}

Widget _systemBadge(BuildContext context) {
  return Tooltip(
    message: 'System block — injected automatically',
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'block_role_system'.tr(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.white.withValues(alpha: 0.4),
          letterSpacing: 0.2,
        ),
      ),
    ),
  );
}

Widget _appendBadge(BuildContext context) {
  return Tooltip(
    message: 'block_append_to_last_user'.tr(),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.cs.primary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'block_append_badge'.tr(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: context.cs.primary,
          letterSpacing: 0.2,
        ),
      ),
    ),
  );
}
