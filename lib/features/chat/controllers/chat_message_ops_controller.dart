// Named public constructor arguments intentionally initialize private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/chat_message.dart';
import '../../../core/state/db_provider.dart';
import '../../../core/utils/time_helpers.dart';
import '../chat_message_service.dart';
import '../chat_session_service.dart';
import '../chat_state.dart';
import '../state/chat_session_write_queue.dart';
import '../state/cached_token_breakdown.dart';
import '../state/context_window_marker.dart';
import '../../../core/llm/regex_service.dart';
import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/summary_providers.dart';
import '../../../shared/widgets/glaze_toast.dart';
import '../../extensions/state/message_variables_notifier.dart';
import '../../personas/persona_list_provider.dart';

/// What became of an edit the reader saved
/// ([ChatMessageOpsController.editMessage]). Said, not swallowed: an edit
/// refused in silence closed the editor over the old text, and the reader
/// could not tell a lost edit from a saved one.
enum MessageEditOutcome {
  /// The new text is in the chat.
  saved,

  /// The text was the message's text already: nothing to write.
  unchanged,

  /// A reply, an image or post-generation work is in flight and the edit
  /// would race it. The reader's text is for the editor to keep.
  busy,

  /// The message is no longer in the chat, or the chat moved on.
  gone,
}

class ChatMessageOpsController {
  Ref _ref;
  final String _charId;
  final void Function(AsyncValue<ChatState>) _setState;
  final AsyncValue<ChatState> Function() _getState;
  final void Function() _invalidateHistory;

  /// Tail of the in-flight session writes, shared with [ChatSwipeController].
  /// Publishing the shortened list before the write makes it easy to fire a
  /// second delete — or a variation switch, or an edit — while the first is
  /// still in its transaction; unserialized, the two session writes interleave
  /// and whichever lands last wins, which puts back messages the delete
  /// already took off screen. Chaining keeps the durable row in UI order.
  final ChatSessionWriteQueue _writes;

  ChatMessageOpsController({
    required Ref ref,
    required String charId,
    required void Function(AsyncValue<ChatState>) setState,
    required AsyncValue<ChatState> Function() getState,
    required void Function() invalidateHistory,
    required ChatSessionWriteQueue writes,
  }) : _ref = ref,
       _charId = charId,
       _setState = setState,
       _getState = getState,
       _invalidateHistory = invalidateHistory,
       _writes = writes;

  /// Hands over the Ref of the provider build under way. The chat notifier
  /// outlives a rebuild of its provider — an invalidation: the author's note
  /// saved, the history screen, cloud sync — and the Ref it was built on does
  /// not: every operation on the stale one found it unmounted and returned in
  /// silence, until the app was restarted. Called from every build.
  void rebind(Ref ref) => _ref = ref;

  ChatMessageService get _messageSvc => ChatMessageService(_ref);

  /// Puts [newContent] in the message at [index] — reasoning between
  /// [tagStart] and [tagEnd] set apart — and says what became of it. A
  /// refusal is logged with its reason, so a chat where saving stopped
  /// working leaves a trace in the session log.
  Future<MessageEditOutcome> editMessage(
    int index,
    String newContent, {
    String? tagStart,
    String? tagEnd,
  }) async {
    if (!_ref.mounted) return MessageEditOutcome.gone;
    final current = _getState().value;
    if (current == null || current.session == null) {
      debugPrint('[edit] refused: no chat is open');
      return MessageEditOutcome.gone;
    }
    if (current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning ||
        current.isStopping) {
      debugPrint(
        '[edit] refused: busy (generating=${current.isGenerating} '
        'image=${current.isGeneratingImage} '
        'postGen=${current.isPostGenRunning})',
      );
      return MessageEditOutcome.busy;
    }
    final messages = current.session!.messages;
    if (index < 0 || index >= messages.length) {
      debugPrint('[edit] refused: index $index of ${messages.length}');
      return MessageEditOutcome.gone;
    }
    final messageId = messages[index].id;
    var edited = _messageSvc.editMessage(
      current.session!,
      index,
      newContent,
      tagStart: tagStart,
      tagEnd: tagEnd,
    );
    // A save with the text left as it was still runs the "run on edit"
    // scripts: saving is how the reader applies them to a message. Only a
    // save that neither the text nor a script changed is nothing to write.
    // The publication is claimed before the script pass when the text
    // changed, as every edit did, and only once there is something to commit
    // otherwise, so a no-op save never claims a turn it does not publish.
    final textChanged = !identical(edited, current.session);
    final claimed = textChanged ? _writes.beginPublication() : null;
    edited = await _applyRunOnEditRegexes(edited, index);
    if (identical(edited, current.session)) {
      return MessageEditOutcome.unchanged;
    }
    final token = claimed ?? _writes.beginPublication();
    final regexContent = edited.messages[index].content;
    ChatSession applyEdit(ChatSession latest, int latestIndex) {
      var result = _messageSvc.editMessage(
        latest,
        latestIndex,
        newContent,
        tagStart: tagStart,
        tagEnd: tagEnd,
      );
      if (result.messages[latestIndex].content != regexContent) {
        result = _messageSvc.editMessage(result, latestIndex, regexContent);
      }
      return result;
    }

    // The script pass above awaited: paint on the chat as it is now, not on
    // the snapshot the save started from.
    if (!_ref.mounted) return MessageEditOutcome.gone;
    final latestState = _getState().value;
    final original = latestState?.session;
    if (latestState == null ||
        original == null ||
        original.id != current.session!.id) {
      debugPrint('[edit] refused: the chat moved on');
      return MessageEditOutcome.gone;
    }
    final latestIndex = original.messages.indexWhere((m) => m.id == messageId);
    if (latestIndex < 0) {
      debugPrint('[edit] refused: $messageId is no longer in the chat');
      return MessageEditOutcome.gone;
    }

    // Optimistic: the bubble takes the new text and the editor closes on the
    // frame of the tap. The commit re-reads and re-encodes the whole session
    // row and reconciles canon state in one transaction, which on a long chat
    // held the editor open long enough to read as a frozen Save button.
    // Generation waits on the write queue, so a reply sent right after still
    // builds its prompt from the durable edit.
    final optimistic = applyEdit(original, latestIndex);
    ChatSessionService.updateCache(optimistic);
    _setState(AsyncData(latestState.copyWith(session: optimistic)));
    _invalidateHistory();
    _dropTokenBreakdown();
    _ref.read(lastVectorLoreTokensProvider(_charId).notifier).state = 0;

    unawaited(
      _commitEdit(
        original: original,
        optimistic: optimistic,
        messageId: messageId,
        index: latestIndex,
        applyEdit: applyEdit,
        token: token,
      ),
    );
    return MessageEditOutcome.saved;
  }

  /// Writes an edit [editMessage] already painted. A failure puts the old
  /// text back — unless something newer owns the chat by then — and says so.
  Future<void> _commitEdit({
    required ChatSession original,
    required ChatSession optimistic,
    required String messageId,
    required int index,
    required ChatSession Function(ChatSession latest, int latestIndex)
    applyEdit,
    required int token,
  }) async {
    final ChatSession updated;
    try {
      // The service of the build under way: a rebuild while this waits its
      // turn leaves an earlier one on an unmounted Ref.
      updated = await _writes.run(
        () => _messageSvc.commitMessageMutation(original, index, applyEdit),
      );
    } catch (e) {
      debugPrint('[edit] commit failed, restoring the message: $e');
      _restoreAfterFailedEdit(original, optimistic);
      GlazeToast.showWithoutContext(
        'error_edit_message_failed'.tr(namedArgs: {'error': '$e'}),
        isError: true,
        duration: 5000,
      );
      return;
    }
    if (!_ref.mounted) return;
    // The row has no such message (deleted under the editor) or no such chat:
    // nothing was written.
    if (identical(updated, original)) {
      debugPrint('[edit] not written: the chat row is gone');
      _restoreAfterFailedEdit(original, optimistic);
      GlazeToast.showWithoutContext(
        'edit_refused_gone'.tr(),
        isWarning: true,
        duration: 4000,
      );
      return;
    }
    if (!updated.messages.any((m) => m.id == messageId)) {
      debugPrint('[edit] not written: $messageId is no longer in the chat');
      GlazeToast.showWithoutContext(
        'edit_refused_gone'.tr(),
        isWarning: true,
        duration: 4000,
      );
    }
    _dropTokenBreakdown();
    _publish(updated, token: token);
  }

  void _restoreAfterFailedEdit(ChatSession original, ChatSession optimistic) {
    if (!_ref.mounted) return;
    final after = _getState().value;
    // Only undo the paint when nothing else has touched the session since —
    // a newer operation owns the state by then.
    if (after == null || !identical(after.session, optimistic)) return;
    ChatSessionService.updateCache(original);
    _setState(AsyncData(after.copyWith(session: original)));
    _invalidateHistory();
  }

  /// Replaces the text of [messageId] (and its active swipe) with [text] on
  /// behalf of an ext-block rewrite. Unlike [editMessage] this runs while
  /// post-generation work is in flight — the rewrite is part of it — and
  /// skips the on-edit regexes, which are for what a person types.
  ///
  /// Returns the committed session, or `null` when the message is gone or the
  /// chat moved on to another session.
  Future<ChatSession?> replaceMessageText(String messageId, String text) async {
    if (!_ref.mounted) return null;
    final current = _getState().value;
    final session = current?.session;
    if (session == null) return null;
    final index = session.messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return null;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessageMutation(
        session,
        index,
        (latest, latestIndex) =>
            _messageSvc.editMessage(latest, latestIndex, text),
      ),
    );
    if (!_ref.mounted) return null;
    _ref.read(cachedTokenBreakdownProvider(_charId).notifier).state = null;
    _publish(updated, token: token);
    return updated;
  }

  Future<ChatSession> _applyRunOnEditRegexes(
    ChatSession session,
    int index,
  ) async {
    if (index < 0 || index >= session.messages.length) return session;
    final scripts = await _ref.read(activeRegexesProvider.future);
    final editScripts = scripts.where((r) => r.runOnEdit).toList();
    if (editScripts.isEmpty) return session;

    final char = await _ref.read(characterRepoProvider).getById(_charId);
    final msg = session.messages[index];
    final placement = msg.role == 'user' ? 1 : 2;
    final personas = _ref.read(personaListProvider).value ?? [];
    final persona = getEffectivePersona(
      personas,
      _charId,
      session.id,
      _ref.read(activePersonaIdProvider),
      _ref.read(personaConnectionsProvider),
    );
    final depth = session.messages.length - 1 - index;
    final ctx = RegexApplyContext(char: char, persona: persona, depth: depth);
    // `isMarkdown: false` on purpose: this pass writes its result back into the
    // session, and a `markdownOnly` script ("Only Format Display" in ST) must
    // never touch stored text. Running it here baked the rendered output into
    // the message — a card-rendering regex replaced its own `{TRK|…}` marker,
    // so after one edit there was nothing left for it to match.
    final content = applyRegexes(
      msg.content,
      placement,
      1,
      editScripts,
      ctx,
      isMarkdown: false,
    );
    if (content == msg.content) return session;
    final newMessages = List<ChatMessage>.from(session.messages);
    newMessages[index] = msg.copyWith(content: content);
    return session.copyWith(
      messages: newMessages,
      updatedAt: currentTimestampSeconds(),
    );
  }

  Future<void> moveMessage(int fromIndex, int toIndex) async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    if (current == null || current.session == null) return;
    if (fromIndex < 0 || fromIndex >= current.session!.messages.length) return;
    if (toIndex < 0 || toIndex >= current.session!.messages.length) return;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessagesMutation(current.session!, (latest) {
        final movedId = current.session!.messages[fromIndex].id;
        final currentIndex = latest.messages.indexWhere((m) => m.id == movedId);
        if (currentIndex < 0) return latest;
        return _messageSvc.moveMessage(latest, currentIndex, toIndex);
      }),
    );
    _publish(updated, token: token);
  }

  Future<void> deleteMessage(int index) async {
    await deleteMessages({index});
  }

  Future<void> deleteMessages(Set<int> indices) async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    final original = current?.session;
    if (current == null || original == null) return;

    final svc = _messageSvc;
    final plan = svc.planDeleteMessages(original, indices);
    if (plan == null) return;

    // Optimistic: drop the bubbles on the frame of the tap. The commit below
    // runs a multi-table transaction (knowledge rollback, memory, snapshots,
    // ledger, embedding index) plus a full session re-encode, which is long
    // enough on a big chat to read as an unresponsive Delete button.
    _writes.beginPublication();
    ChatSessionService.updateCache(plan.session);
    _setState(AsyncData(current.copyWith(session: plan.session)));
    _invalidateHistory();

    try {
      // The service of the build under way, not [svc]: a rebuild while this
      // waits its turn leaves the one above on an unmounted Ref.
      await _writes.run(() => _messageSvc.commitDeleteMessages(original, plan));
    } catch (e) {
      debugPrint('[ChatMessageOps] delete failed, restoring messages: $e');
      if (!_ref.mounted) return;
      final after = _getState().value;
      // Only undo the optimistic write when nothing else has touched the
      // session since — a newer edit/generation owns the state by then, and
      // restoring the pre-delete session would resurrect more than the failure.
      if (after != null && identical(after.session, plan.session)) {
        ChatSessionService.updateCache(original);
        _setState(AsyncData(after.copyWith(session: original)));
        _invalidateHistory();
      }
      GlazeToast.showWithoutContext(
        'error_delete_message_failed'.tr(namedArgs: {'error': '$e'}),
        isError: true,
        duration: 5000,
      );
      return;
    }
    if (!_ref.mounted) return;
    _invalidateHistory();
  }

  /// Applies a plugin's change to the open session's message list through the
  /// same write queue as UI edits. Returns null when no session is open.
  Future<ChatSession?> mutateMessages(
    List<ChatMessage> Function(List<ChatMessage> latest) mutate,
  ) async {
    if (!_ref.mounted) return null;
    final current = _getState().value;
    if (current == null || current.session == null) return null;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessagesMutation(
        current.session!,
        (latest) => latest.copyWith(messages: mutate(latest.messages)),
      ),
    );
    if (!_ref.mounted) return updated;
    _dropTokenBreakdown();
    _publish(updated, token: token);
    return updated;
  }

  Future<void> toggleMessageHidden(int index) async {
    final messages = _getState().value?.session?.messages;
    if (messages == null || index < 0 || index >= messages.length) return;
    final message = messages[index];
    await setMessagesHidden({message.id}, hidden: !message.isHidden);
  }

  /// Hides (or shows) every message in [ids] at once.
  ///
  /// Optimistic: the bubbles change on the frame of the tap and the whole set
  /// goes to the database in one write. Sets the flag rather than flipping
  /// it, so a selection that mixes hidden and shown messages ends up all
  /// one way instead of swapping.
  Future<void> setMessagesHidden(
    Set<String> ids, {
    required bool hidden,
  }) async {
    if (!_ref.mounted || ids.isEmpty) return;
    final current = _getState().value;
    final original = current?.session;
    if (current == null || original == null) return;
    final optimistic = _messageSvc.setMessagesHidden(original, ids, hidden);
    if (identical(optimistic, original)) return;

    final token = _writes.beginPublication();
    ChatSessionService.updateCache(optimistic);
    _setState(AsyncData(current.copyWith(session: optimistic)));
    _invalidateHistory();
    _dropTokenBreakdown();

    final ChatSession updated;
    try {
      updated = await _writes.run(
        () => _messageSvc.commitMessagesMutation(
          original,
          (latest) => _messageSvc.setMessagesHidden(latest, ids, hidden),
        ),
      );
    } catch (e) {
      debugPrint('[ChatMessageOps] hide failed, restoring messages: $e');
      if (!_ref.mounted) return;
      final after = _getState().value;
      if (after != null && identical(after.session, optimistic)) {
        ChatSessionService.updateCache(original);
        _setState(AsyncData(after.copyWith(session: original)));
        _invalidateHistory();
      }
      GlazeToast.showWithoutContext(
        'error_hide_message_failed'.tr(namedArgs: {'error': '$e'}),
        isError: true,
        duration: 5000,
      );
      return;
    }
    if (!_ref.mounted) return;
    _dropTokenBreakdown();
    _publish(updated, token: token);
  }

  /// Eye button on an image attachment: flips whether the image is sent to
  /// the model. Attachments start visible.
  Future<void> toggleImageHidden(int index) async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    if (current == null || current.session == null) return;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessageMutation(
        current.session!,
        index,
        _messageSvc.toggleImageHidden,
      ),
    );
    if (identical(updated, current.session)) return;
    _publish(updated, token: token);
  }

  Future<void> unhideAllMessages() async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    if (current == null || current.session == null) return;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessagesMutation(
        current.session!,
        _messageSvc.unhideAllMessages,
      ),
    );
    if (!_ref.mounted) return;
    _dropTokenBreakdown();
    _publish(updated, token: token);
  }

  Future<void> hideTopMessages(int count) async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    if (current == null || current.session == null) return;
    final token = _writes.beginPublication();
    final updated = await _writes.run(
      () => _messageSvc.commitMessagesMutation(
        current.session!,
        (latest) => _messageSvc.hideTopMessages(latest, count),
      ),
    );
    if (!_ref.mounted) return;
    _dropTokenBreakdown();
    _publish(updated, token: token);
  }

  /// Pins the stepped history anchor on the message at [index]: the next
  /// prompt's history starts there and holds there until that window no
  /// longer fits under the trim trigger (see `ContextCalculator`). The rule in
  /// the chat moves at once. A pin the window cannot hold — the message is too
  /// far back for the room the history has — is undone with a warning, and
  /// the anchor stays where it was.
  Future<void> pinHistoryAnchor(int index) async {
    if (!_ref.mounted) return;
    final session = _getState().value?.session;
    if (session == null || index < 0 || index >= session.messages.length) {
      return;
    }
    final message = session.messages[index];
    // A hidden message is not in the prompt, so the trim could not find it.
    if (message.isHidden) return;
    // Nor is one the summary stands in for: after a run the oldest raw
    // message is the first the history can start at, and the one before it
    // is in a block. Said so, not as "too far back", which no window fixes.
    final view = await _ref
        .read(summaryServiceProvider)
        .getPromptView(session.id, session.messages);
    if (!_ref.mounted) return;
    // The chat may have moved to another session over the await: the pin
    // belongs to the session it was asked on, and so does the check below.
    if (_getState().value?.session?.id != session.id) return;
    if (view?.coveredMessageIds.contains(message.id) ?? false) {
      GlazeToast.warningWithoutContext('history_anchor_pin_summarized'.tr());
      return;
    }
    final previousAnchor = session.historyAnchorId;
    final previousPinned = session.historyAnchorPinned;
    await _writeHistoryAnchor(session.id, message.id, pinned: true);
    if (!_ref.mounted) return;
    final held =
        _ref.read(cachedTokenBreakdownProvider(_charId))?.historyAnchorId ==
        message.id;
    if (held) return;
    GlazeToast.warningWithoutContext('history_anchor_pin_too_far'.tr());
    await _writeHistoryAnchor(
      session.id,
      previousAnchor,
      pinned: previousPinned,
    );
  }

  /// Lets the stepped trim place the anchor again: the pin goes, and the
  /// anchor it marked stays until the trim moves it.
  Future<void> unpinHistoryAnchor() async {
    if (!_ref.mounted) return;
    final session = _getState().value?.session;
    if (session == null || !session.historyAnchorPinned) return;
    await _writeHistoryAnchor(
      session.id,
      session.historyAnchorId,
      pinned: false,
    );
  }

  /// Writes the anchor and its pin to the session's vars, publishes them on
  /// the open chat so the next prompt build reads them, and recounts the
  /// prompt so the CONTEXT LIMIT rule moves with them.
  Future<void> _writeHistoryAnchor(
    String sessionId,
    String? anchorId, {
    required bool pinned,
  }) async {
    final token = _writes.beginPublication();
    final vars = await _writes.run(
      () =>
          _ref.read(chatRepoProvider).updateSessionVarsJson(sessionId, (vars) {
            if (anchorId == null) {
              vars.remove(ChatSessionX.historyAnchorVarKey);
            } else {
              vars[ChatSessionX.historyAnchorVarKey] = anchorId;
            }
            if (pinned && anchorId != null) {
              vars[ChatSessionX.historyAnchorPinnedVarKey] = '1';
            } else {
              vars.remove(ChatSessionX.historyAnchorPinnedVarKey);
            }
            return vars;
          }),
    );
    if (!_ref.mounted) return;
    if (!_writes.isCurrentPublication(token)) return;
    final latest = _getState().value;
    final session = latest?.session;
    if (latest == null || session == null || session.id != sessionId) return;
    _setState(
      AsyncData(
        latest.copyWith(
          session: session.copyWith(
            sessionVars: {
              for (final entry in vars.entries)
                entry.key: entry.value.toString(),
            },
          ),
        ),
      ),
    );
    _dropTokenBreakdown();
    await recountContextWindow(_ref, _charId);
  }

  /// Hiding a message takes it out of the prompt exactly the way editing one
  /// rewrites it, so the cached breakdown now describes a prompt that no
  /// longer exists. Without this the drawer, the context card and the Context
  /// screen's first paint show a budget that still counts the hidden messages.
  void _dropTokenBreakdown() {
    _ref.read(cachedTokenBreakdownProvider(_charId).notifier).state = null;
  }

  /// Publishes [updated] on top of the *latest* state instead of the snapshot
  /// the operation started from. These commits now queue behind any pending
  /// delete, so the flags another path flipped meanwhile (generation, session
  /// switch) must survive.
  ///
  /// Drops the write when the chat moved to a different session while the
  /// commit was in flight, or when [token] is no longer the newest claim —
  /// this row predates whatever is on screen (typically a delete that already
  /// painted its shortened list), and repainting it would undo that.
  void _publish(ChatSession updated, {required int token}) {
    if (!_ref.mounted) return;
    if (!_writes.isCurrentPublication(token)) return;
    final latest = _getState().value;
    if (latest == null || latest.session == null) return;
    if (latest.session!.id != updated.id) return;
    _invalidateHistory();
    _setState(AsyncData(latest.copyWith(session: updated)));
  }

  Future<void> clearChat() async {
    if (!_ref.mounted) return;
    final current = _getState().value;
    if (current == null || current.session == null) return;
    final token = _writes.beginPublication();
    final cleared = await _writes.run(
      () => ChatSessionService(_ref).clearChat(_charId, current.session!),
    );
    if (!_ref.mounted) return;
    if (!_writes.isCurrentPublication(token)) return;
    _ref.read(messageVariablesProvider.notifier).clearSession(cleared.id);
    _invalidateHistory();
    // The chat moved on while the clear was committing: the cleared session
    // is not the one on screen.
    if (_getState().value?.session?.id != current.session!.id) return;
    _setState(AsyncData(ChatState(session: cleared)));
  }
}
