import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/haptics.dart';
import '../../../core/state/db_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/glaze_action_button.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/glaze_text_field.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../chat_provider.dart';
import '../composer_pins_provider.dart';
import '../hidden_composer_actions_provider.dart';
import '../quick_reply_icons.dart';
import '../quick_replies_provider.dart';
import 'action_glyph.dart';
import 'drawer_panel_scaffold.dart';
import 'magic_drawer_models.dart';
import 'magic_drawer_widgets.dart';
import '../../plugins/widgets/plugin_action_cards.dart';

class QuickRepliesPanel extends ConsumerStatefulWidget {
  final String charId;
  final VoidCallback? onClose;
  final Future<bool> Function()? beforeGeneration;

  /// Edit mode, owned by the hosting [ChatDrawerPanel] so one pencil toggles
  /// both tabs at once.
  final bool editing;

  /// Asks the host to turn edit mode on when a long-press drag starts a
  /// reorder.
  final VoidCallback? onEditingRequested;

  /// See [ChatDrawerPanel.listLayout].
  final bool listLayout;

  const QuickRepliesPanel({
    super.key,
    required this.charId,
    this.onClose,
    this.beforeGeneration,
    this.editing = false,
    this.onEditingRequested,
    this.listLayout = false,
  });

  @override
  ConsumerState<QuickRepliesPanel> createState() => _QuickRepliesPanelState();
}

class _QuickRepliesPanelState extends ConsumerState<QuickRepliesPanel> {
  int? _draggingIndex;
  int? _hoverIndex;
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Runs one of the composer's own buttons from its card.
  ///
  /// Attach, fullscreen and guidance all land on the composer, so the drawer
  /// hands them back to it through [ComposerActionBridge] and then gets out of
  /// the way — every one of them wants the message box next.
  void _handleActionTap(ComposerAction action) {
    if (widget.editing) return;
    ref.read(composerActionBridgeProvider).run(action);
    widget.onClose?.call();
  }

  Future<void> _handleTap(QuickReply reply) async {
    if (widget.editing) {
      await _showEditSheet(existing: reply);
      return;
    }
    final notifier = ref.read(chatProvider(widget.charId).notifier);
    if (await widget.beforeGeneration?.call() == false) return;
    if (!mounted) return;
    if (reply.isContinueAction) {
      await notifier.continueMessage();
    } else if (reply.text.trim().isNotEmpty) {
      await notifier.sendMessage(reply.text);
    }
    widget.onClose?.call();
  }

  Future<void> _remove(String id) async {
    await ref.read(quickRepliesProvider.notifier).remove(id);
  }

  /// Puts a built-in insert action away. Reversible from the "+" sheet.
  void _hideAction(ComposerAction action) {
    Haptics.mediumImpact();
    unawaited(ref.read(hiddenComposerActionsProvider.notifier).hide(action));
  }

  /// Reorders by reply id, not by grid position: the grid hides replies that
  /// are pinned to the composer row, so a drop's display index is not an index
  /// into the stored list.
  Future<void> _moveItem(
    List<QuickReply> all,
    String movingId,
    String targetId,
  ) async {
    final from = all.indexWhere((r) => r.id == movingId);
    final to = all.indexWhere((r) => r.id == targetId);
    if (from < 0 || to < 0 || from == to) return;
    await ref.read(quickRepliesProvider.notifier).reorder(from, to);
    if (mounted) setState(() => _hoverIndex = null);
  }

  Future<void> _showAddSheet() => showQuickRepliesAddSheet(context, ref);

  Future<void> _showEditSheet({QuickReply? existing}) =>
      showQuickReplyEditSheet(context, ref, existing: existing);

  String _previewText(QuickReply reply) => quickReplyPreviewText(reply);

  @override
  Widget build(BuildContext context) {
    final repliesAsync = ref.watch(quickRepliesProvider);
    final allReplies = repliesAsync.value ?? const <QuickReply>[];
    final pins = ref.watch(composerPinsProvider).value ?? const <ComposerPin>[];
    final hiddenIds =
        ref.watch(hiddenComposerActionsProvider).value ?? const <String>{};
    final translationEnabled = ref.watch(
      pipelineSettingsProvider.select((p) => p.translation.enabled),
    );

    // Anything pinned to the composer's row is dropped from the grid: the two
    // must never offer the same button twice. The stored order is untouched, so
    // the row's down-arrow puts a card back exactly where it came from.
    //
    // Attach / fullscreen / guidance lead the grid as a fixed block. They are
    // composer behaviour rather than user content, so they have a home rather
    // than a position: nothing to reorder, nothing to delete. The two insert
    // buttons sit in the same block but may be hidden — they have no feature
    // behind them to lose, so edit mode offers them a hide badge, and the "+"
    // sheet below is where a hidden one comes back.
    final actions = [
      for (final action in ComposerAction.demotable)
        if (!pins.contains(ComposerPin.action(action)) &&
            !hiddenIds.contains(action.id) &&
            (action != ComposerAction.translate || translationEnabled))
          action,
    ];
    final replies = [
      for (final reply in allReplies)
        if (!pins.contains(ComposerPin.reply(reply.id))) reply,
    ];
    final list = widget.listLayout;

    final content = RawScrollbar(
      controller: _scrollController,
      padding: const EdgeInsets.only(top: kDrawerContentTopInset),
      thickness: 3,
      radius: const Radius.circular(3),
      thumbColor: Colors.white24,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = list
                ? constraints.maxWidth
                : (constraints.maxWidth - 24 - 12) / 3;
            var cellIndex = 0;
            return SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(
                list ? 0 : 12,
                kDrawerContentTopInset,
                list ? 0 : 12,
                16 + MediaQuery.of(context).padding.bottom,
              ),
              child: MagicCardGrid(
                columns: list ? 1 : 3,
                runSpacing: list ? 0 : 8,
                cells: [
                  for (final action in actions)
                    SizedBox(
                      width: itemWidth,
                      child: Builder(
                        builder: (context) {
                          final card = MagicCard(
                            key: ValueKey('action-${action.id}'),
                            item: MagicDrawerCardItem(
                              def: MagicDrawerItemDef(
                                id: action.id,
                                label: action.label,
                                icon: action.icon,
                                glyph: action.glyph,
                                category: MagicDrawerCategory.session,
                              ),
                            ),
                            editing: widget.editing,
                            hovered: false,
                            onTap: () => _handleActionTap(action),
                            onDelete: () {},
                            deletable: false,
                            onHide: action.isInsert
                                ? () => _hideAction(action)
                                : null,
                            listRow: list,
                          );
                          // Draggable but not a drop target: this block has a
                          // fixed home order, so the only move it accepts is
                          // upwards, into the composer's row.
                          return LongPressDraggable<ComposerPin>(
                            data: ComposerPin.action(action),
                            delay: const Duration(milliseconds: 300),
                            onDragStarted: () {
                              Haptics.mediumImpact();
                              if (!widget.editing) {
                                widget.onEditingRequested?.call();
                              }
                            },
                            feedback: MagicDragFeedback(
                              width: itemWidth,
                              listRow: list,
                              child: card,
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.25,
                              child: card,
                            ),
                            child: card,
                          );
                        },
                      ),
                    ),
                  for (final reply in replies)
                    Builder(
                      builder: (context) {
                        final index = cellIndex++;
                        final card = MagicCard(
                          item: MagicDrawerCardItem(
                            def: MagicDrawerItemDef(
                              id: reply.id,
                              label: reply.label,
                              icon: reply.icon,
                              category: MagicDrawerCategory.session,
                            ),
                            status: _previewText(reply),
                          ),
                          editing: widget.editing,
                          hovered:
                              _hoverIndex == index && _draggingIndex != index,
                          onTap: () => _handleTap(reply),
                          onDelete: () => _remove(reply.id),
                          deletable: !reply.isBuiltIn,
                          listRow: list,
                        );

                        return SizedBox(
                          width: itemWidth,
                          // [ComposerPin] payload, so the very same drag can
                          // end in the composer's row — the only way to pin a
                          // card now that the grid carries no badge for it.
                          // Drops that stay here are guarded to replies this
                          // grid is showing, so neither a pinned button nor a
                          // Tools card can reshuffle it.
                          child: DragTarget<ComposerPin>(
                            onWillAcceptWithDetails: (details) {
                              final incoming = details.data;
                              if (incoming.kind != ComposerPinKind.reply ||
                                  incoming.refId == reply.id ||
                                  !replies.any(
                                    (r) => r.id == incoming.refId,
                                  )) {
                                return false;
                              }
                              setState(() => _hoverIndex = index);
                              return true;
                            },
                            onLeave: (_) {
                              if (_hoverIndex == index) {
                                setState(() => _hoverIndex = null);
                              }
                            },
                            onAcceptWithDetails: (details) {
                              _moveItem(
                                allReplies,
                                details.data.refId,
                                reply.id,
                              );
                            },
                            builder: (context, _, _) {
                              return LongPressDraggable<ComposerPin>(
                                data: ComposerPin.reply(reply.id),
                                delay: const Duration(milliseconds: 300),
                                onDragStarted: () {
                                  Haptics.mediumImpact();
                                  if (!widget.editing) {
                                    widget.onEditingRequested?.call();
                                  }
                                  setState(() => _draggingIndex = index);
                                },
                                onDragEnd: (_) {
                                  setState(() {
                                    _draggingIndex = null;
                                    _hoverIndex = null;
                                  });
                                },
                                feedback: MagicDragFeedback(
                                  width: itemWidth,
                                  listRow: list,
                                  child: card,
                                ),
                                childWhenDragging: Opacity(
                                  opacity: 0.25,
                                  child: card,
                                ),
                                child: card,
                              );
                            },
                          ),
                        );
                      },
                    ),
                  // Composer actions of enabled plugins.
                  ...pluginActionCards(
                    context,
                    ref,
                    charId: widget.charId,
                    kind: PluginActionKind.composer,
                    itemWidth: itemWidth,
                    listRow: list,
                    editing: widget.editing,
                    beforeRun: widget.onClose,
                  ),
                  // Always last, never gated on edit mode: the "+" in the grid
                  // is how a new user learns this tab is theirs to fill.
                  SizedBox(
                    width: itemWidth,
                    child: AddMagicCard(
                      onTap: () => _showAddSheet(),
                      listRow: list,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    // The chrome (background, drag handle, header) belongs to the hosting
    // [ChatDrawerPanel] — this is only the tab body.
    return PanelLoadingOverlay(
      loading: repliesAsync.isLoading && allReplies.isEmpty,
      child: content,
    );
  }
}

/// The line under a quick reply's label in the Actions tab.
String quickReplyPreviewText(QuickReply reply) {
  if (reply.isContinueAction) return 'quick_reply_continue_hint'.tr();
  final t = reply.text.replaceAll('\n', ' ').trim();
  return t.isEmpty ? '—' : t;
}

/// The Actions tab's "+" sheet: create a quick reply, or bring back a hidden
/// insert action.
///
/// One entry point instead of a bare create form, because a hidden button has
/// nowhere else to be restored from — it is gone from the grid by design.
Future<void> showQuickRepliesAddSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final hiddenIds =
      ref.read(hiddenComposerActionsProvider).value ?? const <String>{};
  final hiddenActions = [
    for (final action in ComposerAction.values)
      if (action.isInsert && hiddenIds.contains(action.id)) action,
  ];
  // Read before the sheet opens: the drawer that asked for it may be gone by
  // the time it closes.
  final hidden = ref.read(hiddenComposerActionsProvider.notifier);
  final result = await GlazeBottomSheet.show<_AddSheetResult>(
    context,
    title: 'action_add'.tr(),
    child: _ActionsAddSheet(hiddenActions: hiddenActions),
  );
  if (!context.mounted || result == null) return;
  final restore = result.restore;
  if (restore != null) {
    await hidden.show(restore);
  } else {
    await showQuickReplyEditSheet(context, ref);
  }
}

/// The add / edit sheet of one quick reply ([existing] null to create one).
Future<void> showQuickReplyEditSheet(
  BuildContext context,
  WidgetRef ref, {
  QuickReply? existing,
}) async {
  final reply = existing;
  final isNew = reply == null;
  // Read before the sheet opens: on mobile the form's keyboard closes the
  // drawer, which disposes whoever opened it, so `ref` is dead by the time
  // the user taps Add / Save / Delete.
  final notifier = ref.read(quickRepliesProvider.notifier);
  // Uses the shared Glaze sheet (glass surface + handle + header) instead of
  // a bare Material sheet, which rendered as a plain light slab.
  await GlazeBottomSheet.show<void>(
    context,
    title: isNew ? 'action_create_new'.tr() : 'action_edit'.tr(),
    child: _QuickReplyEditForm(
      initialLabel: reply?.label ?? '',
      initialText: reply?.text ?? '',
      initialIconId: reply?.iconId,
      isNew: isNew,
      // Continue runs the app's continue-generation call; it has no prompt
      // body to edit and no delete button, so the form drops both.
      builtIn: reply?.isBuiltIn ?? false,
      onSubmit: (label, text, iconId) async {
        if (isNew) {
          await notifier.add(label, text, iconId: iconId);
        } else {
          await notifier.edit(
            reply.id,
            label: label,
            text: text,
            iconId: iconId,
            clearIcon: iconId == null,
          );
        }
      },
      onDelete: (isNew || reply.isBuiltIn)
          ? null
          : () => notifier.remove(reply.id),
    ),
  );
}

/// Add / edit form for a single quick reply, hosted inside a
/// [GlazeBottomSheet]. Owns its text controllers so the sheet can be dismissed
/// (and the form disposed) without the caller having to keep them alive.
class _QuickReplyEditForm extends StatefulWidget {
  final String initialLabel;
  final String initialText;

  /// The card's chosen glyph, or null for the built-in default.
  final String? initialIconId;
  final bool isNew;

  /// True for a built-in action: the prompt field is replaced by a note
  /// explaining what the card does, since its text is never sent.
  final bool builtIn;
  final Future<void> Function(String label, String text, String? iconId)
  onSubmit;
  final Future<void> Function()? onDelete;

  const _QuickReplyEditForm({
    required this.initialLabel,
    required this.initialText,
    required this.isNew,
    required this.onSubmit,
    this.initialIconId,
    this.builtIn = false,
    this.onDelete,
  });

  @override
  State<_QuickReplyEditForm> createState() => _QuickReplyEditFormState();
}

class _QuickReplyEditFormState extends State<_QuickReplyEditForm> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _textCtrl;

  /// Null until the card picks a glyph — and again if it picks the same one
  /// twice, which is how the default is chosen back.
  String? _iconId;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.initialLabel);
    _textCtrl = TextEditingController(text: widget.initialText);
    _iconId = widget.initialIconId;
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final label = _labelCtrl.text.trim();
    if (label.isEmpty) return;
    final text = _textCtrl.text;
    // Captured before the pop — this State is disposed by the time the write
    // completes, so `widget` must not be touched afterwards.
    final onSubmit = widget.onSubmit;
    final iconId = _iconId;
    Navigator.of(context).pop();
    await onSubmit(label, text, iconId);
  }

  Future<void> _delete() async {
    final onDelete = widget.onDelete;
    if (onDelete == null) return;
    Navigator.of(context).pop();
    await onDelete();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlazeTextField(
            controller: _labelCtrl,
            expandTitle: 'label_block_name'.tr(),
            autofocus: widget.isNew,
            textInputAction: TextInputAction.next,
            label: 'label_block_name'.tr(),
            hint: 'placeholder_block_name'.tr(),
          ),
          const SizedBox(height: 12),
          _IconPicker(
            selected: _iconId,
            // Tapping the selected glyph clears it, so the built-in default is
            // reachable without a "none" swatch that would have to explain
            // itself.
            onSelect: (id) => setState(() => _iconId = _iconId == id ? null : id),
          ),
          const SizedBox(height: 12),
          if (widget.builtIn)
            _BuiltInNote(text: 'quick_reply_builtin_note'.tr())
          else
            GlazeTextField(
              controller: _textCtrl,
              expandTitle: 'label_content'.tr(),
              maxLines: 4,
              label: 'label_content'.tr(),
              hint: 'placeholder_prompt_text'.tr(),
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              if (widget.onDelete != null)
                GlazeActionButton(
                  icon: Icons.delete_outline,
                  label: 'btn_delete'.tr(),
                  tone: GlazeActionTone.destructive,
                  onTap: _delete,
                ),
              const Spacer(),
              GlazeActionButton(
                icon: Icons.close_rounded,
                label: 'btn_cancel'.tr(),
                tone: GlazeActionTone.neutral,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              GlazeActionButton(
                icon: Icons.check_rounded,
                label: widget.isNew ? 'action_add'.tr() : 'btn_save'.tr(),
                tone: GlazeActionTone.primary,
                onTap: _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Glyph swatches for the card being edited.
///
/// One scrolling row rather than a wrap of all thirty-odd: this form sits in a
/// bottom sheet with the keyboard up, and a five-row grid pushed the prompt
/// field and the Save button off the bottom of it. A picker sheet on top of a
/// picker sheet would be worse again.
class _IconPicker extends StatefulWidget {
  final String? selected;
  final ValueChanged<String> onSelect;

  const _IconPicker({required this.selected, required this.onSelect});

  @override
  State<_IconPicker> createState() => _IconPickerState();
}

class _IconPickerState extends State<_IconPicker> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    // Open on the card's own glyph rather than at the start of the strip: a
    // card edited a second time should show what it already has.
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelected());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _revealSelected() {
    final selected = widget.selected;
    if (selected == null || !mounted || !_controller.hasClients) return;
    final index = kQuickReplyIcons.keys.toList().indexOf(selected);
    if (index < 0) return;
    const stride = 48.0; // swatch + spacing
    final viewport = _controller.position.viewportDimension;
    _controller.jumpTo(
      (index * stride - viewport / 2 + stride / 2).clamp(
        _controller.position.minScrollExtent,
        _controller.position.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'quick_reply_icon'.tr(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            itemCount: kQuickReplyIcons.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final entry = kQuickReplyIcons.entries.elementAt(index);
              return _IconSwatch(
                icon: entry.value,
                active: entry.key == widget.selected,
                onTap: () => widget.onSelect(entry.key),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _IconSwatch extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _IconSwatch({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = context.cs.primary;
    return SizedBox(
      width: 40,
      height: 40,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        tint: active ? accent : context.cs.surface,
        border: Border.all(
          color: active
              ? accent.withValues(alpha: 0.6)
              : context.cs.onSurface.withValues(alpha: 0.08),
        ),
        child: Center(
          child: Icon(
            icon,
            size: 20,
            color: active ? Colors.white : context.cs.onSurface,
          ),
        ),
      ),
    );
  }
}

/// What the Actions tab's "+" sheet returns: a request to create a reply, or
/// the hidden insert action the user picked to bring back.
class _AddSheetResult {
  final ComposerAction? restore;

  const _AddSheetResult.createReply() : restore = null;

  const _AddSheetResult.restore(this.restore);
}

/// The "+" sheet body: the create-reply row, then the hidden insert actions.
class _ActionsAddSheet extends StatelessWidget {
  final List<ComposerAction> hiddenActions;

  const _ActionsAddSheet({required this.hiddenActions});

  void _pop(BuildContext context, _AddSheetResult result) {
    Navigator.of(context, rootNavigator: true).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AddSheetRow(
            icon: Icons.add,
            label: 'action_create_new'.tr(),
            onTap: () => _pop(context, const _AddSheetResult.createReply()),
          ),
          if (hiddenActions.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Text(
                'composer_action_hidden'.tr().toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: context.cs.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ),
            for (final action in hiddenActions)
              _AddSheetRow(
                icon: action.icon,
                glyph: action.glyph,
                label: action.label,
                onTap: () => _pop(context, _AddSheetResult.restore(action)),
              ),
          ],
        ],
      ),
    );
  }
}

class _AddSheetRow extends StatelessWidget {
  final IconData icon;
  final String? glyph;
  final String label;
  final VoidCallback onTap;

  const _AddSheetRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.glyph,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            ActionGlyph(
              icon: icon,
              glyph: glyph,
              size: 20,
              color: context.cs.onSurface.withValues(alpha: 0.85),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 15, color: context.cs.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Explains why a built-in action has no prompt body and no delete button,
/// standing in for the text field the other cards get.
class _BuiltInNote extends StatelessWidget {
  final String text;

  const _BuiltInNote({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: context.cs.primary.withValues(alpha: 0.08),
        border: Border.all(color: context.cs.primary.withValues(alpha: 0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 16, color: context.cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
