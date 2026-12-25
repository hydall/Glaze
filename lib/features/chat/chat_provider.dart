import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../core/llm/generation_phase.dart';
import '../../core/llm/tokenizer.dart';
import '../../core/models/chat_message.dart';
import '../../core/db/repositories/lorebook_use_manifest_repo.dart';
import '../../core/utils/id_generator.dart';
import '../../core/utils/time_helpers.dart';
import '../../core/state/db_provider.dart';
import '../../core/state/persona_resolution.dart';
import '../chat_history/chat_history_provider.dart';
import '../translation/translation_service.dart';
import 'abort_handler.dart';
import 'chat_session_service.dart';
import 'chat_state.dart';
import '../../core/state/agent_providers.dart';
import 'services/agents/agent_turn_service.dart';
import '../../core/models/agent_binding.dart';
import '../../core/models/agent_definition.dart';
import 'editing_message_provider.dart';
import 'generating_sessions_provider.dart';
import 'image_recovery_service.dart';
import 'controllers/chat_message_ops_controller.dart';
import 'controllers/chat_swipe_controller.dart';
import 'controllers/chat_session_controller.dart';
import 'controllers/chat_draft_controller.dart';
import 'services/generation_pipeline.dart';
import 'services/impersonation_service.dart';
import 'services/variation_error_state.dart';
import 'state/chat_session_write_queue.dart';
import 'state/generation_phase_provider.dart';
import '../extensions/services/extension_post_gen_service.dart';
import '../../core/plugins/plugin_hooks.dart';

final chatProvider =
    AsyncNotifierProvider.family<ChatNotifier, ChatState, String>(
      ChatNotifier.new,
    );

final streamingStateProvider = StateProvider.family<StreamingState, String>(
  (ref, _) => const StreamingState(),
);

/// Transient state for an in-flight (or just-finished) impersonation. The
/// compose bar watches this: while [active] it mirrors [text] into the input
/// and locks editing; when it flips to inactive the streamed text is left in
/// the box for the user to edit and send. Mirrors Glaze's `isImpersonating` +
/// `inputValue` streaming.
class ImpersonationState {
  final bool active;
  final String text;
  const ImpersonationState({this.active = false, this.text = ''});
}

final impersonationStateProvider =
    StateProvider.family<ImpersonationState, String>(
      (ref, _) => const ImpersonationState(),
    );

/// One-shot signal that impersonation could not start because the effective
/// preset has no `impersonationPrompt`. The chat screen listens and surfaces a
/// prompt to configure it, then clears the flag.
final impersonationNeedsConfigProvider = StateProvider.family<bool, String>(
  (ref, _) => false,
);

class ChatNotifier extends AsyncNotifier<ChatState> {
  ChatNotifier(this.arg);

  final String arg;
  bool _buildComplete = false;
  bool _sendInFlight = false;

  /// Bumped by every send that paints optimistically, so the sweep in that
  /// send's `finally` can tell its own [ChatState.isSendPending] from one a
  /// later send has since set.
  int _sendPendingSeq = 0;

  /// Sends between their first line and their end, by request id, and the
  /// ones among them the user stopped before the reply started. A stopped
  /// send is rolled back up to the durable append (its text goes back into
  /// the composer); after it, the message stays and no reply runs.
  int _sendRequestSeq = 0;
  final Set<int> _activeSends = {};
  final Set<int> _stoppedSends = {};
  int _sessionChangesInFlight = 0;

  /// The instruction a guided impersonation ran with, waiting for the message
  /// it produced to be sent. Glaze stamped the *user* message with it so the
  /// bubble names what steered the text it carries; the send consumes it, and
  /// an impersonation started without an instruction clears it.
  String? _pendingImpersonationGuidance;

  /// Reflects the active session's generation state into
  /// [generatingSessionsProvider]. Called on every state transition; membership
  /// updates are idempotent so streaming chunks don't churn the registry.
  void _syncGeneratingRegistry(AsyncValue<ChatState> next) {
    final s = next.value;
    final sessionId = s?.session?.id;
    final generating = s != null && (s.isGenerating || s.isPostGenRunning);
    final registry = ref.read(generatingSessionsProvider.notifier);

    // A session switch mid-generation must not leave the previous session
    // stuck showing the indicator.
    final prevId = _registeredGeneratingSessionId;
    if (prevId != null && prevId != sessionId) {
      registry.unmark(prevId);
      _registeredGeneratingSessionId = null;
    }

    if (sessionId == null) return;
    if (generating) {
      registry.mark(sessionId);
      _registeredGeneratingSessionId = sessionId;
    } else {
      registry.unmark(sessionId);
      if (_registeredGeneratingSessionId == sessionId) {
        _registeredGeneratingSessionId = null;
      }
    }
  }

  /// The sessionId currently marked in [generatingSessionsProvider] by this
  /// notifier, so a session switch can clear the stale entry.
  String? _registeredGeneratingSessionId;

  @override
  Future<ChatState> build() async {
    ref.keepAlive();
    _sessionCtrl = _createSessionController(ref);
    // These are built once and keep their state through a rebuild, so they
    // are handed the Ref of this build rather than made again.
    _abortHandler.rebind(ref);
    _messageOpsCtrl.rebind(ref);
    _swipeCtrl.rebind(ref);
    _draftCtrl.rebind(ref);
    // Mirror this character's generation state into the global registry so the
    // chat list can show a live "typing" indicator for the session without
    // building its full state. Generation outlives the chat screen
    // (`keepAlive`), so the entry persists until the reply actually finishes.
    listenSelf(
      (_, AsyncValue<ChatState> next) => _syncGeneratingRegistry(next),
    );
    _buildComplete = false;
    final existing = await _sessionSvc.findExistingSession(arg);
    if (!ref.mounted) return const ChatState();
    if (_buildComplete) {
      return state.value ?? ChatState(session: existing);
    }
    if (existing != null) {
      final fixed = _fixupSwipesWithImageResults(existing);
      if (!identical(fixed, existing)) {
        await ref.read(chatRepoProvider).put(fixed);
        ChatSessionService.updateCache(fixed);
        if (!ref.mounted) return const ChatState();
      }
      final start = fixed.messages.length > ChatState.initialPageSize
          ? fixed.messages.length - ChatState.initialPageSize
          : 0;
      final result = ChatState(session: fixed, visibleStartIndex: start);
      _buildComplete = true;
      return result;
    }
    final session = await _sessionSvc.createInitialSession(arg);
    if (!ref.mounted) return const ChatState();
    _buildComplete = true;
    return ChatState(session: session);
  }

  /// Takes the chat's variables as they now stand in the database, after
  /// something outside the chat wrote them (a Tavo plugin's `chat`
  /// variables), so the prompt's `{{getvar}}` and the ExtBlocks see them.
  void adoptSessionVars(String sessionId, Map<String, String> vars) {
    final current = state.value;
    final session = current?.session;
    if (current == null || session == null || session.id != sessionId) return;
    if (mapEquals(session.sessionVars, vars)) return;
    state = AsyncData(
      current.copyWith(session: session.copyWith(sessionVars: vars)),
    );
  }

  void loadOlderMessages() {
    final current = state.value;
    if (current == null || !current.hasMoreOlder || current.isLoadingOlder) {
      return;
    }

    final newStart = current.visibleStartIndex > ChatState.olderPageSize
        ? current.visibleStartIndex - ChatState.olderPageSize
        : 0;
    state = AsyncData(
      current.copyWith(visibleStartIndex: newStart, isLoadingOlder: false),
    );
  }

  /// Widens the scrollback window to hold the message at [index] — a search
  /// hit further back than the reader has scrolled. The page can only scroll
  /// to a message it holds, so the window grows to a page before it, the way
  /// scrolling up loads one. No-op when the message is already in it.
  void revealMessageIndex(int index) {
    final current = state.value;
    if (current == null || index < 0 || index >= current.visibleStartIndex) {
      return;
    }
    final newStart = index > ChatState.olderPageSize
        ? index - ChatState.olderPageSize
        : 0;
    state = AsyncData(current.copyWith(visibleStartIndex: newStart));
  }

  late final AbortHandler _abortHandler = AbortHandler(
    ref: ref,
    charId: arg,
    setState: (s) {
      state = s;
    },
    getState: () => state,
    mutateSession: (sessionId, mutate) => ref
        .read(chatRepoProvider)
        .mutateSession(
          sessionId: sessionId,
          mutate: mutate,
          updatedAt: currentTimestampSeconds(),
        ),
    loadSession: ref.read(chatRepoProvider).getById,
  );

  void setCancelToken(CancelToken token, {required int genId}) =>
      _abortHandler.setCancelToken(token, genId: genId);

  bool get isGeneratingImage => _abortHandler.isGeneratingImage;

  ChatSession _fixupSwipesWithImageResults(ChatSession session) =>
      ImageRecoveryService.fixupSwipesWithImageResults(session);

  void abortImageGeneration() => _abortHandler.abortImageGeneration();
  Future<void> abortGeneration() {
    // Stop is offered from the tap of Send on, not only once the reply runs:
    // a send still on its way to the pipeline is called off here.
    if (_activeSends.isNotEmpty) {
      _stoppedSends.addAll(_activeSends);
      final current = state.value;
      if (current != null && current.isSendPending) {
        state = AsyncData(current.copyWith(isSendPending: false));
      }
    }
    return _abortHandler.abortGeneration();
  }

  bool _isSendStopped(int request) => _stoppedSends.contains(request);
  void cancelImageGeneration() => _abortHandler.cancelImageGeneration();
  Future<void> retryImageGeneration() async =>
      _imageRecoverySvc.retryImageGeneration();
  Future<void> findImageOnDisk(
    String messageId,
    String instruction, {
    int? blockIndex,
  }) async => _imageRecoverySvc.findImageOnDisk(
    messageId,
    instruction,
    blockIndex: blockIndex,
  );
  Future<void> selectImageVariant(
    String messageId,
    int blockIndex,
    int variantIndex,
  ) async =>
      _imageRecoverySvc.selectImageVariant(messageId, blockIndex, variantIndex);
  final Set<String> _queuedImageRetries = <String>{};
  Future<void> retryImageGenerationForMessage(
    String messageId, {
    bool failedOnly = false,
    int? blockIndex,
  }) async {
    // Per-image retries of the same message are distinct jobs, so the guard
    // keys on the block too — only a repeated tap on one block is dropped.
    final queueKey = '$messageId#${blockIndex ?? 'all'}';
    if (!_queuedImageRetries.add(queueKey)) return;
    try {
      await _imageRecoverySvc.retryImageGenerationForMessage(
        messageId,
        failedOnly: failedOnly,
        blockIndex: blockIndex,
      );
    } finally {
      _queuedImageRetries.remove(queueKey);
    }
  }

  ChatSessionService get _sessionSvc => ChatSessionService(ref);
  ImageRecoveryService get _imageRecoverySvc => ImageRecoveryService(
    ref: ref,
    charId: arg,
    setImgGenCancelToken: (t) {
      _abortHandler.imgGenCancelToken = t;
    },
    getImgGenCancelToken: () => _abortHandler.imgGenCancelToken,
    currentGeneration: () => _abortHandler.currentGenId,
    isCurrentGeneration: _abortHandler.isCurrentGen,
    setState: (s) {
      state = s;
    },
    getState: () => state,
  );

  // Controllers
  //
  // Message deletion, variation switches and edits all write the same session
  // row, and every one of them re-reads the durable row inside its own
  // transaction. One queue shared by all of them keeps those writes in UI
  // order — otherwise a swipe committed while a delete is still in flight
  // reads the pre-delete message list and writes it straight back, which is
  // how deleted messages reappeared on the next variation switch.
  final ChatSessionWriteQueue _sessionWrites = ChatSessionWriteQueue();

  late final _messageOpsCtrl = ChatMessageOpsController(
    ref: ref,
    charId: arg,
    setState: (s) {
      state = s;
    },
    getState: () => state,
    invalidateHistory: _invalidateHistory,
    writes: _sessionWrites,
  );

  late final _swipeCtrl = ChatSwipeController(
    ref: ref,
    charId: arg,
    setState: (s) {
      state = s;
    },
    getState: () => state,
    invalidateHistory: _invalidateHistory,
    writes: _sessionWrites,
  );

  late ChatSessionController _sessionCtrl;

  ChatSessionController _createSessionController(Ref buildRef) =>
      ChatSessionController(
        ref: buildRef,
        charId: arg,
        setState: (s) {
          state = s;
        },
        getState: () => state,
        invalidateHistory: _invalidateHistory,
        fixupSwipesWithImageResults: _fixupSwipesWithImageResults,
      );

  late final _draftCtrl = ChatDraftController(
    ref: ref,
    setState: (s) {
      state = s;
    },
    getState: () => state,
    writes: _sessionWrites,
  );

  void _invalidateHistory() => ref.invalidate(chatHistoryProvider);

  // Delegate methods to controllers
  Future<MessageEditOutcome> editMessage(
    int index,
    String newContent, {
    String? tagStart,
    String? tagEnd,
  }) => _messageOpsCtrl.editMessage(
    index,
    newContent,
    tagStart: tagStart,
    tagEnd: tagEnd,
  );

  /// Replaces a message's text for an ext-block rewrite; see
  /// [ChatMessageOpsController.replaceMessageText].
  Future<ChatSession?> replaceMessageText(String messageId, String text) =>
      _messageOpsCtrl.replaceMessageText(messageId, text);

  Future<void> moveMessage(int fromIndex, int toIndex) =>
      _messageOpsCtrl.moveMessage(fromIndex, toIndex);

  Future<void> deleteMessage(int index) => _messageOpsCtrl.deleteMessage(index);

  Future<void> deleteMessages(Set<int> indices) =>
      _messageOpsCtrl.deleteMessages(indices);

  /// Plugin message writes (`glaze.messages.*`). Refused while a reply is
  /// being generated so a plugin cannot race the stream.
  Future<ChatSession?> mutateMessagesForPlugin(
    List<ChatMessage> Function(List<ChatMessage> latest) mutate,
  ) {
    final current = state.value;
    if (current == null ||
        current.isGenerating ||
        current.isSendPending ||
        current.isStopping ||
        current.isPostGenRunning) {
      throw StateError('The chat is busy generating');
    }
    return _messageOpsCtrl.mutateMessages(mutate);
  }

  Future<void> toggleMessageHidden(int index) =>
      _messageOpsCtrl.toggleMessageHidden(index);

  Future<void> setMessagesHidden(Set<String> ids, {required bool hidden}) =>
      _messageOpsCtrl.setMessagesHidden(ids, hidden: hidden);

  Future<void> toggleImageHidden(int index) =>
      _messageOpsCtrl.toggleImageHidden(index);

  Future<void> unhideAllMessages() => _messageOpsCtrl.unhideAllMessages();

  /// See [ChatMessageOpsController.pinHistoryAnchor].
  Future<void> pinHistoryAnchor(int index) =>
      _messageOpsCtrl.pinHistoryAnchor(index);

  /// See [ChatMessageOpsController.unpinHistoryAnchor].
  Future<void> unpinHistoryAnchor() => _messageOpsCtrl.unpinHistoryAnchor();

  Future<void> hideTopMessages(int count) =>
      _messageOpsCtrl.hideTopMessages(count);

  Future<void> clearChat() => _messageOpsCtrl.clearChat();

  Future<void> setSwipe(int messageIndex, int swipeId) async {
    await _swipeCtrl.setSwipe(messageIndex, swipeId);
    _dispatchSwipeScripts();
  }

  Future<void> changeSwipe(
    int messageIndex,
    int dir, {
    bool fromSwipe = false,
  }) async {
    await _swipeCtrl.changeSwipe(messageIndex, dir, fromSwipe: fromSwipe);
    _dispatchSwipeScripts();
  }

  /// Ext-block scripts that answer to a swipe. They run on every swipe, to an
  /// existing variant or to a new one, as in the original extension, and do
  /// not hold up the swipe itself.
  void _dispatchSwipeScripts() {
    if (!ref.mounted) return;
    final session = state.value?.session;
    if (session == null || session.id.isEmpty) return;
    unawaited(
      ref
          .read(extensionPostGenServiceProvider)
          .runSwipeScripts(
            charId: arg,
            sessionId: session.id,
            messages: session.messages,
          )
          .catchError((Object e) {
            debugPrint('[ChatNotifier] swipe scripts failed: $e');
          }),
    );
  }

  Future<void> changeAgentSwipe(
    int messageIndex,
    int dir, {
    bool fromSwipe = false,
  }) => _swipeCtrl.changeAgentSwipe(messageIndex, dir, fromSwipe: fromSwipe);

  Future<void> deleteActiveSwipe(int messageIndex) =>
      _swipeCtrl.deleteActiveSwipe(messageIndex);

  Future<void> deleteActiveAgentSwipe(int messageIndex) =>
      _swipeCtrl.deleteActiveAgentSwipe(messageIndex);

  Future<void> setGreeting(int messageIndex, int direction) =>
      _swipeCtrl.setGreeting(messageIndex, direction);

  /// Jumps straight to blue sub-swipe [agentSwipeId] (variation picker).
  Future<void> setAgentSwipe(int messageIndex, int agentSwipeId) =>
      _swipeCtrl.setAgentSwipe(messageIndex, agentSwipeId);

  /// See [ChatSwipeController.greetingOptions].
  Future<List<String>> greetingOptions() => _swipeCtrl.greetingOptions();

  Future<void> switchSession(int sessionIndex) {
    // The message an impersonation wrote stays in the composer of the chat it
    // was written for; another session's first message must not inherit its
    // instruction.
    _pendingImpersonationGuidance = null;
    return _runSessionChange(() => _sessionCtrl.switchSession(sessionIndex));
  }

  Future<void> createNewSession() {
    _pendingImpersonationGuidance = null;
    return _runSessionChange(_sessionCtrl.createNewSession);
  }

  Future<List<ChatSession>> getSessions() => _sessionCtrl.getSessions();

  Future<ChatSession?> branchSession(int index) async {
    _sessionChangesInFlight++;
    try {
      return await _sessionCtrl.branchSession(index);
    } finally {
      _sessionChangesInFlight--;
    }
  }

  Future<void> newSession() => _runSessionChange(_sessionCtrl.createNewSession);

  Future<void> _runSessionChange(Future<void> Function() operation) async {
    _sessionChangesInFlight++;
    try {
      await operation();
    } finally {
      _sessionChangesInFlight--;
    }
  }

  Future<void> saveDraft(String draftText) => _draftCtrl.saveDraft(draftText);

  /// Starts a send only when this notifier can take ownership immediately and
  /// resolves true after the user message is durably appended. UI callers keep
  /// the composer intact on a busy guard or persistence failure.
  Future<bool> trySendMessage(
    String text, {
    String? guidanceText,
    List<String> imageDataUrls = const [],
  }) {
    if (!ref.mounted ||
        _sendInFlight ||
        _sessionChangesInFlight > 0 ||
        ref.read(editingMessageIdProvider(arg)) != null) {
      return Future.value(false);
    }
    final current = state.value;
    if (current == null ||
        current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning) {
      return Future.value(false);
    }

    final durableAcceptance = Completer<bool>();
    unawaited(
      _sendMessage(
        text,
        guidanceText: guidanceText,
        imageDataUrls: imageDataUrls,
        durableAcceptance: durableAcceptance,
      ).catchError((Object error, StackTrace stackTrace) {
        debugPrint('[ChatNotifier] accepted send failed: $error\n$stackTrace');
        if (!durableAcceptance.isCompleted) {
          durableAcceptance.complete(false);
        }
      }),
    );
    return durableAcceptance.future;
  }

  Future<void> sendMessage(
    String text, {
    String? guidanceText,
    List<String> imageDataUrls = const [],
  }) => _sendMessage(
    text,
    guidanceText: guidanceText,
    imageDataUrls: imageDataUrls,
  );

  Future<void> _sendMessage(
    String text, {
    String? guidanceText,
    List<String> imageDataUrls = const [],
    Completer<bool>? durableAcceptance,
  }) async {
    // Claimed on the first line, before any wait, so a Stop tapped while the
    // send is still queued behind a write already reaches it.
    final request = ++_sendRequestSeq;
    _activeSends.add(request);
    try {
      await _runSend(
        request,
        text,
        guidanceText: guidanceText,
        imageDataUrls: imageDataUrls,
        durableAcceptance: durableAcceptance,
      );
    } finally {
      _activeSends.remove(request);
      _stoppedSends.remove(request);
    }
  }

  Future<void> _runSend(
    int request,
    String text, {
    String? guidanceText,
    List<String> imageDataUrls = const [],
    Completer<bool>? durableAcceptance,
  }) async {
    if (!ref.mounted) {
      durableAcceptance?.complete(false);
      return;
    }
    await _sessionWrites.settle();
    await _abortHandler.settled;
    if (!ref.mounted) {
      durableAcceptance?.complete(false);
      return;
    }
    if (ref.read(editingMessageIdProvider(arg)) != null) {
      durableAcceptance?.complete(false);
      return;
    }
    if (_sendInFlight) {
      durableAcceptance?.complete(false);
      return;
    }
    if (ref.read(editingMessageIdProvider(arg)) != null) {
      durableAcceptance?.complete(false);
      return;
    }
    final current = state.value;
    if (current == null ||
        current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning ||
        _isSendStopped(request)) {
      durableAcceptance?.complete(false);
      return;
    }
    _sendInFlight = true;
    debugPrint('[generation] accepted send');
    // Claimed before the try so the `finally` sweep can see it. Bumped here
    // rather than at the optimistic paint: the claim order is the tap order.
    final sendPendingToken = ++_sendPendingSeq;

    try {
      // Auto-translation rewrites the outgoing text *before* it is stored, so
      // the model, the saved history and the context all get the translation
      // rather than the original. A failure keeps the original text.
      final translation = ref.read(pipelineSettingsProvider).translation;
      // Plugins see the text exactly as typed, before translation, and may
      // rewrite it or cancel the send (`send:before`). The runtime shows
      // the plugin's reason; a rejected send puts the text back in the
      // composer.
      final pluginHooks = ref.read(pluginHookRegistryProvider).forChat(arg);
      var hookedText = text;
      if (pluginHooks != null) {
        final hook = await pluginHooks.beforeSend(text, source: 'ui');
        if (!ref.mounted || hook.cancelled) return;
        hookedText = hook.text;
        if (hookedText.trim().isEmpty && imageDataUrls.isEmpty) return;
      }
      if (_isSendStopped(request)) return;
      var outgoingText = hookedText;
      if (translation.enabled &&
          translation.autoTranslateUser &&
          hookedText.trim().isNotEmpty) {
        outgoingText = await _autoTranslateOutgoing(
          hookedText,
          translation.inputLanguage,
          sessionId: current.session!.id,
        );
        if (!ref.mounted || _isSendStopped(request)) return;
      }
      // Stamp the message with the persona that sent it. The id is what the
      // chat resolves against later (a renamed persona keeps naming its old
      // messages correctly, a deleted one falls back to the letter avatar);
      // the name is the snapshot that survives the persona being deleted.
      final sendingPersona = ref.read(
        effectivePersonaForChatProvider((
          charId: arg,
          sessionId: current.session!.id,
        )),
      );
      // Attachments are stored split across `imagePath` (the first) and
      // `extraImagePaths` (the rest) — see [splitAttachments].
      final attachments = splitAttachments(
        imageDataUrls.take(maxMessageAttachments).toList(),
      );
      // Guided generation puts its instruction on the user message, so the
      // bubble shows what the reply was steered by. A guided impersonation
      // leaves its instruction pending instead — it belongs to the message
      // that impersonation wrote, which is this one.
      final pendingImpersonation = _pendingImpersonationGuidance;
      _pendingImpersonationGuidance = null;
      final effectiveGuidance =
          (guidanceText != null && guidanceText.isNotEmpty)
          ? guidanceText
          : pendingImpersonation;
      final effectiveGuidanceType =
          (guidanceText == null || guidanceText.isEmpty) &&
              pendingImpersonation != null
          ? 'IMPERSONATION'
          : 'GENERATION';

      final userMsg = ChatMessage(
        id: generateId(),
        role: 'user',
        content: outgoingText,
        timestamp: DateTime.now().millisecondsSinceEpoch,
        tokens: estimateTokens(outgoingText),
        imagePath: attachments.imagePath,
        extraImagePaths: attachments.extraImagePaths,
        personaId: sendingPersona?.id,
        personaName: sendingPersona?.name,
        guidanceText: effectiveGuidance,
        guidanceType: effectiveGuidanceType,
      );

      // Only the assistant *immediately* before the new message is accepted —
      // `ChatRepo.appendUserMessageAndAcceptCurrentVariation` enforces exactly
      // that and refuses the whole write otherwise. Scanning back past a
      // trailing user message (a send aborted before anything streamed leaves
      // one) named an older variation, so the append was silently dropped and
      // the message the user just sent disappeared.
      final trailing = current.messages.isEmpty ? null : current.messages.last;
      final acceptedAssistant = trailing?.role == 'assistant' ? trailing : null;
      final expectedAcceptedVariation = acceptedAssistant == null
          ? null
          : LorebookUseGenerationIdentity(
              sessionId: current.session!.id,
              messageId: acceptedAssistant.id,
              swipeId: acceptedAssistant.swipeId,
              agentSwipeId: acceptedAssistant.agentSwipeId,
            );

      // Show the user bubble immediately, but do not publish the generation
      // state (and therefore the assistant placeholder) until the user message
      // has been durably appended. This preserves the visual and durable causal
      // order even when a long chat takes time to encode and persist.
      //
      // `isSendPending` covers exactly that gap: the bubble is on screen, the
      // reply is on its way, and the WebView must not stamp a Regenerate
      // button under a message it is about to answer. Cleared atomically with
      // the `isGenerating` publish below, and swept in this method's `finally`
      // for the paths that return before ever reaching it.
      final optimisticSession = current.session!.copyWith(
        messages: [...current.messages, userMsg],
        draft: '',
        updatedAt: currentTimestampSeconds(),
      );
      // The typing bubble goes up with this paint, so name the phase now —
      // otherwise it shows the default "Generating…" for the whole durable
      // write, which is the claim this label exists to stop making.
      setGenerationPhase(ref, arg, GenerationPhase.preparing);
      // The bubble is painted from the streaming state, so it must be empty
      // before the bubble exists. `GenerationPipeline.run` clears it too, but
      // that is a whole durable append later — anything the previous run left
      // behind would be the reply the user just read, shown again under the
      // message they just sent until the first token replaces it.
      _abortHandler.clearStreaming();
      state = AsyncData(
        current.copyWith(session: optimisticSession, isSendPending: true),
      );
      await _yieldToFrame();
      if (!ref.mounted) return;
      if (_isSendStopped(request)) {
        // Stopped before anything was written: take the bubble back down.
        // The composer gets the text back from the refused acceptance.
        final latest = state.value;
        if (latest != null && latest.session?.id == current.session!.id) {
          state = AsyncData(
            latest.copyWith(session: current.session, isSendPending: false),
          );
        }
        return;
      }

      final updatedSession = expectedAcceptedVariation == null
          ? await ref
                .read(chatRepoProvider)
                .appendUserMessageAndClearDraft(
                  sessionId: current.session!.id,
                  message: userMsg,
                  updatedAt: currentTimestampSeconds(),
                )
          : await ref
                .read(chatRepoProvider)
                .appendUserMessageAndAcceptCurrentVariation(
                  sessionId: current.session!.id,
                  message: userMsg,
                  expectedPrecedingAssistant: expectedAcceptedVariation,
                  updatedAt: currentTimestampSeconds(),
                );
      if (!ref.mounted) return;
      if (updatedSession == null) {
        // The session row is gone — roll the optimistic append back.
        state = AsyncData(current);
        return;
      }
      // The append is now durable, so later setup work must not keep the
      // composer blocked if a tracker or post-generation stage stalls.
      _sendInFlight = false;
      if (durableAcceptance != null && !durableAcceptance.isCompleted) {
        durableAcceptance.complete(true);
      }
      ChatSessionService.updateCache(updatedSession);
      _invalidateHistory();
      final afterWrite = state.value;
      // The session may have changed, or another operation (regenerate/continue)
      // may have started generating while the durable append was in flight —
      // bail out in either case.
      if (afterWrite == null ||
          afterWrite.isGenerating ||
          afterWrite.session?.id != updatedSession.id) {
        return;
      }
      if (_isSendStopped(request)) {
        // Stopped while the message was being written: it stays, the reply
        // never starts.
        state = AsyncData(
          afterWrite.copyWith(session: updatedSession, isSendPending: false),
        );
        return;
      }
      state = AsyncData(
        afterWrite.copyWith(
          session: updatedSession,
          isGenerating: true,
          isSendPending: false,
          generationStartTime: DateTime.now(),
        ),
      );

      // Run the `afterUser` extension blocks before the reply, as the
      // original extension does, so what they produce or inject reaches it.
      // A block marked background does not hold this up; a failing one is
      // logged and the reply goes ahead.
      await _dispatchAfterUserBlocks(updatedSession);
      if (!ref.mounted) return;
      // Stopping while those blocks ran stops the reply too.
      final afterUserBlocks = state.value;
      if (afterUserBlocks == null ||
          !afterUserBlocks.isGenerating ||
          afterUserBlocks.session?.id != updatedSession.id) {
        return;
      }
      pluginHooks?.notify('send:after', {
        'chatId': updatedSession.id,
        'source': 'ui',
        'text': outgoingText,
      });

      try {
        // Commit the exact visible green/blue swipe, never whichever Ledger
        // call happened to finish most recently.
        //
        // Deliberately after the `isGenerating` publish: these are three more
        // DB round-trips, and the typing bubble is injected off that flag, so
        // running them in front of it delayed the bubble by their full cost on
        // every send. They still run before `_runGeneration`, which is the
        // ordering that matters — prompt assembly reads the committed snapshot
        // and the activated facts. Inside this `try` so a failure settles the
        // generation state it now runs behind, instead of escaping with
        // `isGenerating` stuck true.
        await _commitAcceptedVariation(current.session!.id, acceptedAssistant);
        if (!ref.mounted) return;

        final charRepo = ref.read(characterRepoProvider);
        final character = await charRepo.getById(arg);
        if (!ref.mounted) return;
        if (character != null) {
          final talkativeness = character.extensions['talkativeness'];
          if (talkativeness is num && talkativeness < 1.0) {
            final roll = DateTime.now().microsecond % 100 / 100.0;
            if (roll > talkativeness) {
              _abortHandler.clearStreaming();
              state = AsyncData(
                current.copyWith(session: updatedSession, isGenerating: false),
              );
              return;
            }
          }
        }

        // Stopped while the variation was being committed.
        final beforeRun = state.value;
        if (beforeRun == null ||
            !beforeRun.isGenerating ||
            beforeRun.session?.id != updatedSession.id) {
          return;
        }
        // A user-side rewrite block may have changed the message just sent.
        final latestSession = beforeRun.session;
        await _runGeneration(
          latestSession?.id == updatedSession.id
              ? latestSession!
              : updatedSession,
          current,
          guidanceText: guidanceText,
        );
      } catch (e, st) {
        debugPrint('[ChatNotifier] send setup failed: $e\n$st');
        if (!ref.mounted) return;
        final latest = state.value;
        if (latest?.session?.id == updatedSession.id) {
          state = AsyncData(
            latest!.copyWith(
              isGenerating: false,
              isGeneratingImage: false,
              isPostGenRunning: false,
              error: e.toString(),
            ),
          );
        }
      }
    } finally {
      if (durableAcceptance != null && !durableAcceptance.isCompleted) {
        durableAcceptance.complete(false);
      }
      _sendInFlight = false;
      _clearSendPending(sendPendingToken);
      // A send that never reached the pipeline (session gone, ownership lost,
      // a throw) owns the phase it set above and has to put it back. The
      // pipeline already resets it on the paths that did reach it, so this is
      // a no-op there; the guard keeps it from clobbering whichever run took
      // ownership instead.
      final settled = state.value;
      if (settled != null &&
          !settled.isGenerating &&
          !settled.isPostGenRunning) {
        setGenerationPhase(ref, arg, GenerationPhase.idle);
      }
    }
  }

  /// Rewrites an outgoing message into [targetLanguageCode] before it is sent,
  /// so the model and the stored history receive the translation.
  ///
  /// Raises the typing bubble and names the phase while it runs — the send has
  /// not reached the pipeline yet, so nothing else would show the reader that
  /// work is happening. A failed or empty translation quietly returns the
  /// original text; a message must never be lost to a translator outage.
  Future<String> _autoTranslateOutgoing(
    String text,
    String targetLanguageCode, {
    required String sessionId,
  }) async {
    setGenerationPhase(ref, arg, GenerationPhase.translatingUser);
    final before = state.value;
    if (before != null && before.session?.id == sessionId) {
      state = AsyncData(before.copyWith(isSendPending: true));
    }
    try {
      final translated = await ref
          .read(translationServiceProvider)
          .translate(
            text: text,
            targetLanguageCode: targetLanguageCode,
            sessionId: sessionId,
          );
      return translated.trim().isEmpty ? text : translated;
    } catch (e) {
      debugPrint('[ChatNotifier] auto-translate outgoing failed: $e');
      return text;
    }
  }

  /// Drops [ChatState.isSendPending] if [token]'s send still owns it. The
  /// normal path clears the flag atomically with the `isGenerating` publish;
  /// this covers the returns that never get there (session gone, ownership
  /// lost, a throw) so the Regenerate button cannot stay withheld for the rest
  /// of the session. A newer send owns a newer token and is left alone.
  void _clearSendPending(int token) {
    if (token != _sendPendingSeq) return;
    if (!ref.mounted) return;
    final latest = state.value;
    if (latest == null || !latest.isSendPending) return;
    state = AsyncData(latest.copyWith(isSendPending: false));
  }

  /// Records that the assistant variation the user was looking at when they
  /// sent is the accepted one: commits its tracker snapshot and activates the
  /// knowledge facts anchored to it. No-op when the send had no preceding
  /// assistant message, or when that variation carries no snapshot.
  Future<void> _commitAcceptedVariation(
    String sessionId,
    ChatMessage? acceptedAssistant,
  ) async {
    if (acceptedAssistant == null) return;
    final snapshotRepo = ref.read(trackerSnapshotRepoProvider);
    final committedSnapshot = await snapshotRepo.getByAnchor(
      sessionId: sessionId,
      messageId: acceptedAssistant.id,
      swipeId: acceptedAssistant.swipeId,
      agentSwipeId: acceptedAssistant.agentSwipeId,
    );
    if (committedSnapshot == null) return;
    if (!ref.mounted) return;
    await snapshotRepo.commit(
      sessionId: committedSnapshot.sessionId,
      messageId: committedSnapshot.messageId,
      swipeId: committedSnapshot.swipeId,
      agentSwipeId: committedSnapshot.agentSwipeId,
    );
    if (!ref.mounted) return;
    await ref
        .read(characterKnowledgeFactRepoProvider)
        .activateAnchor(
          sessionId: sessionId,
          messageId: committedSnapshot.messageId,
          swipeId: committedSnapshot.swipeId,
          agentSwipeId: committedSnapshot.agentSwipeId,
        );
  }

  /// Waits for the pending frame to be built before returning, so an
  /// optimistic state update is actually pushed to the WebView bridge before
  /// the caller starts heavy synchronous work (session JSON encode/decode) on
  /// the UI isolate. Without this the update is scheduled but the frame that
  /// carries it can be starved until the write finishes — exactly the delay
  /// the optimistic update exists to remove. The timeout keeps the send path
  /// alive if no frame is produced (e.g. the app is backgrounded).
  Future<void> _yieldToFrame() async {
    Future<void>? endOfFrame;
    try {
      endOfFrame = SchedulerBinding.instance.endOfFrame;
    } catch (e) {
      // No binding (headless / unit tests) — there is no frame to wait on.
      debugPrint('[ChatNotifier] frame yield skipped: $e');
    }
    if (endOfFrame == null) return;
    await endOfFrame.timeout(
      const Duration(milliseconds: 200),
      onTimeout: () {},
    );
  }

  Future<void> _dispatchAfterUserBlocks(ChatSession session) async {
    try {
      if (!ref.mounted) return;
      final charRepo = ref.read(characterRepoProvider);
      final character = await charRepo.getById(arg);
      if (!ref.mounted) return;
      if (character == null) return;
      final post = ref.read(extensionPostGenServiceProvider);
      await post.runAfterUserBlocks(
        charId: arg,
        session: session,
        character: character,
        persona: ref.read(
          effectivePersonaForChatProvider((charId: arg, sessionId: session.id)),
        ),
      );
    } catch (e) {
      debugPrint('[ChatNotifier] afterUser dispatch failed: $e');
    }
  }

  Future<void> regenerateLastAssistant({String? guidanceText}) async {
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    if (state.value?.isGenerating == true ||
        state.value?.isPostGenRunning == true) {
      await abortGeneration();
    }
    await _sessionWrites.settle();
    await _abortHandler.settled;
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    final current = state.value;
    if (current == null ||
        current.session == null ||
        current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning) {
      return;
    }
    final lastIdx = current.messages.length - 1;
    if (lastIdx < 0) return;

    final lastMsg = current.messages[lastIdx];

    if (lastMsg.role == 'user') {
      state = AsyncData(
        current.copyWith(
          isGenerating: true,
          generationStartTime: DateTime.now(),
        ),
      );
      final promptSession = current.session!.copyWith(
        messages: current.messages,
        updatedAt: currentTimestampSeconds(),
      );
      // Re-running the reply to a guided message re-uses that message's own
      // instruction: it is the one its bubble shows, so a regenerate that
      // dropped it would answer a prompt the chat no longer describes.
      await _runGeneration(
        promptSession,
        current,
        saveSession: current.session!,
        guidanceText: guidanceText ?? lastMsg.guidanceText,
      );
      return;
    }

    // Guidance on a reply that already exists is a guided *swipe*: the new
    // variation carries it, and the bubble shows it for as long as that
    // variation is the one on screen.
    final guidanceType = guidanceText != null && guidanceText.trim().isNotEmpty
        ? 'SWIPE'
        : 'GENERATION';

    final prevAssistant = lastMsg;
    final regenTargetId = prevAssistant.id;
    _abortHandler.restorationMessage = prevAssistant;

    // The reply always lands as a *new* variation (`SavedMessageWriter`
    // appends it to `swipes[]`), so open that slot the moment the run starts
    // instead of when the text arrives: the counter steps N/N → N+1/N+1 on the
    // tap. This is UI-only — `saveSession` below is the untouched pre-regen
    // session, so nothing extra is persisted. Cancelling puts it back: the
    // abort path reloads the durable row when nothing streamed, and rebuilds
    // `swipes[]` from `restorationMessage` + the partial text when it did.
    //
    // A regenerate over an error replaces it rather than adding beside it:
    // `regenBaseOf` leaves the failed variation out of what the run builds on
    // (the restoration snapshot above still holds it, for a cancel).
    final base = regenBaseOf(prevAssistant);
    final pendingSwipes = [...base.swipes, ''];
    final pendingSwipesMeta = [...base.swipesMeta, <String, dynamic>{}];

    final clearedMsg = prevAssistant.copyWith(
      content: '',
      reasoning: null,
      isTyping: true,
      genTime: null,
      tokens: null,
      ttftMs: null,
      time: null,
      isError: false,
      swipes: pendingSwipes,
      swipeId: pendingSwipes.length - 1,
      swipesMeta: pendingSwipesMeta,
      // The pending variation owns the instruction from the moment it opens,
      // so the block is up while the reply streams; a plain regenerate clears
      // whatever the previous variation showed.
      guidanceText: guidanceType == 'SWIPE' ? guidanceText : null,
      guidanceType: guidanceType,
    );
    final clearedMessages = [...current.messages];
    clearedMessages[lastIdx] = clearedMsg;
    final clearedSession = current.session!.copyWith(
      messages: clearedMessages,
      updatedAt: currentTimestampSeconds(),
    );

    state = AsyncData(
      ChatState(
        session: clearedSession,
        isGenerating: true,
        generationStartTime: DateTime.now(),
        regenTargetId: regenTargetId,
        visibleStartIndex: current.visibleStartIndex,
      ),
    );

    final promptMessages = [...current.messages];
    promptMessages.removeAt(lastIdx);
    final promptSession = current.session!.copyWith(
      messages: promptMessages,
      updatedAt: currentTimestampSeconds(),
    );

    await _runGeneration(
      promptSession,
      current,
      saveSession: current.session!,
      guidanceText: guidanceText,
      guidanceType: guidanceType,
      regenTargetId: regenTargetId,
      previousSwipes: base.swipes,
      previousSwipeId: base.droppedActiveError ? 0 : base.activeIndex,
      previousReasoning: prevAssistant.reasoning,
      previousGenTime: prevAssistant.genTime,
      previousTokens: prevAssistant.tokens,
      previousTtftMs: prevAssistant.ttftMs,
      previousSwipesMeta: base.swipesMeta,
    );
  }

  /// Impersonation: generate the user's next message from the preset's
  /// `impersonationPrompt` and stream it into the compose box (never into the
  /// chat). Optional [guidanceText] steers it via the guided-impersonation
  /// wrapper. Mirrors hydall/Glaze `startImpersonation`.
  Future<void> impersonate({String? guidanceText}) async {
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    await _sessionWrites.settle();
    await _abortHandler.settled;
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    final current = state.value;
    if (current == null ||
        current.session == null ||
        current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning) {
      return;
    }
    final session = current.session!;
    // Held for the message this run is about to write: the send stamps it on
    // the user bubble as GUIDED IMPERSONATION. An unguided run clears it so a
    // previous instruction cannot follow an unrelated message.
    _pendingImpersonationGuidance =
        (guidanceText != null && guidanceText.trim().isNotEmpty)
        ? guidanceText.trim()
        : null;
    // Impersonation never restores a chat message on abort — clear any stale
    // restoration target left by a prior regenerate so Stop only drops the
    // streamed input text.
    _abortHandler.restorationMessage = null;
    final genId = _abortHandler.nextGenId();
    final service = ImpersonationService(
      ref: ref,
      charId: arg,
      isAborted: () => !_abortHandler.isCurrentGen(genId),
    );

    // A guided run can stand on the guided-impersonation wrapper alone (it
    // always has the default to fall back on), so a preset without a base
    // impersonation prompt only blocks the unguided one.
    final impersonationPrompt =
        service.resolveImpersonationPrompt(session.id) ??
        (_pendingImpersonationGuidance != null ? '' : null);
    if (impersonationPrompt == null) {
      ref.read(impersonationNeedsConfigProvider(arg).notifier).state = true;
      return;
    }

    ref.read(impersonationStateProvider(arg).notifier).state =
        const ImpersonationState(active: true, text: '');
    state = AsyncData(
      current.copyWith(isGenerating: true, generationStartTime: DateTime.now()),
    );

    try {
      await service.run(
        session: session,
        impersonationPrompt: impersonationPrompt,
        guidanceText: guidanceText,
        setCancelToken: (token) =>
            _abortHandler.setCancelToken(token, genId: genId),
        onDelta: (text) {
          if (!ref.mounted || !_abortHandler.isCurrentGen(genId)) return;
          ref.read(impersonationStateProvider(arg).notifier).state =
              ImpersonationState(active: true, text: text);
        },
      );
    } catch (e, st) {
      debugPrint('[ChatNotifier] impersonation failed: $e\n$st');
    } finally {
      if (ref.mounted) {
        // Settle the impersonation state (keep whatever text streamed so far so
        // the user can edit/send it) regardless of who won the genId race.
        final impersonation = ref.read(impersonationStateProvider(arg));
        if (impersonation.active) {
          ref.read(impersonationStateProvider(arg).notifier).state =
              ImpersonationState(active: false, text: impersonation.text);
        }
        // Only clear the generating flag if this run still owns the slot; an
        // abort/newer generation already reset it otherwise.
        if (_abortHandler.isCurrentGen(genId)) {
          final latest = state.value;
          if (latest != null && latest.isGenerating) {
            state = AsyncData(latest.copyWith(isGenerating: false));
          }
        }
      }
    }
  }

  /// Extend the trailing assistant message with a fresh generation, then fold
  /// the result back into that message. Runs the ordinary chat pipeline —
  /// same transport, same protocol, same post-generation stages as a send —
  /// with the continue instruction injected right after the reply being
  /// extended. See `docs/INVARIANTS.md` INV-CM1..INV-CM4.
  Future<void> continueMessage() async {
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    await _sessionWrites.settle();
    await _abortHandler.settled;
    if (!ref.mounted) return;
    if (ref.read(editingMessageIdProvider(arg)) != null) return;
    final current = state.value;
    if (current == null ||
        current.session == null ||
        current.isGenerating ||
        current.isGeneratingImage ||
        current.isPostGenRunning) {
      return;
    }
    final lastIdx = current.messages.length - 1;
    if (lastIdx < 0) return;
    final lastMsg = current.messages[lastIdx];
    if (lastMsg.role != 'assistant') {
      // Nothing to extend when the user spoke last — the useful action there
      // is a plain reply to that message. `regenerateLastAssistant` already
      // routes a trailing user message through the full generation pipeline
      // (post-gen stages included), so reuse it instead of continuing an
      // assistant message that is no longer at the end of the chat.
      if (lastMsg.role == 'user') await regenerateLastAssistant();
      return;
    }

    // Continuation never rolls a message back on abort; drop any restoration
    // snapshot a previous regenerate left behind so Stop cannot re-append it.
    _abortHandler.restorationMessage = null;
    state = AsyncData(
      current.copyWith(
        isGenerating: true,
        generationStartTime: DateTime.now(),
        continuationTargetId: lastMsg.id,
      ),
    );

    final promptSession = current.session!.copyWith(
      messages: current.messages,
      updatedAt: currentTimestampSeconds(),
    );
    await _runGeneration(promptSession, current, continueTargetId: lastMsg.id);
  }

  Future<void> _runGeneration(
    ChatSession session,
    ChatState current, {
    ChatSession? saveSession,
    String? guidanceText,
    String guidanceType = 'GENERATION',
    List<String>? previousSwipes,
    int previousSwipeId = 0,
    String? previousReasoning,
    String? previousGenTime,
    int? previousTokens,
    int? previousTtftMs,
    List<Map<String, dynamic>>? previousSwipesMeta,
    String? regenTargetId,
    String? continueTargetId,
  }) {
    final genId = _abortHandler.nextGenId();
    // The typing bubble is already on screen (isGenerating flipped true just
    // before this call), so name the phase it is actually in rather than
    // letting it claim the model is writing while the prompt is still being
    // assembled. Every later transition is published from the stage that
    // owns it; the pipeline resets to idle on the way out.
    setGenerationPhase(ref, arg, GenerationPhase.preparing);
    final pipeline = GenerationPipeline(
      ref: ref,
      charId: arg,
      abortHandler: _abortHandler,
      setState: (s) {
        state = s;
      },
      getState: () => state,
    );
    return pipeline.run(
      genId: genId,
      session: session,
      saveSession: saveSession,
      guidanceText: guidanceText,
      guidanceType: guidanceType,
      previousSwipes: previousSwipes,
      previousSwipeId: previousSwipeId,
      previousReasoning: previousReasoning,
      previousGenTime: previousGenTime,
      previousTokens: previousTokens,
      previousTtftMs: previousTtftMs,
      previousSwipesMeta: previousSwipesMeta,
      regenTargetId: regenTargetId,
      continueTargetId: continueTargetId,
    );
  }

  /// Re-run Post Clean on an existing assistant message. Appends a new
  /// 'cleaned' blue sub-swipe built from the final (agentSwipes[0]) text. See
  /// [GenerationPipeline.rerunCleaner].
  Future<void> rerunCleaner(String messageId) async {
    final session = _idleSessionForAgents();
    if (session == null) return;
    final postAgents = await _enabledPostAgents(session.id);
    if (!ref.mounted) return;
    await _agentPipeline().rerunCleaner(
      sessionId: session.id,
      messageId: messageId,
      postAgents: postAgents,
    );
  }

  /// Context agents running by hand, so a second tap does not repeat one.
  final _manualAgentRuns = <String>{};

  /// Runs [agent] by hand, whatever its cadence. A context agent's answer
  /// waits for the next reply; a `text_rewrite` or `ledger_update` agent works
  /// on the last reply. The outcome is in the run log.
  Future<AgentRunNowOutcome> runAgentNow(AgentDefinition agent) async {
    final session = _idleSessionForAgents();
    if (session == null) return AgentRunNowOutcome.busy;
    if (agent.resultType == AgentResultType.contextInjection) {
      if (!_manualAgentRuns.add(agent.id)) return AgentRunNowOutcome.busy;
      try {
        final result = await ref
            .read(agentTurnServiceProvider)
            .runNow(agent: agent, charId: arg, session: session);
        return result.ok ? AgentRunNowOutcome.done : AgentRunNowOutcome.failed;
      } finally {
        _manualAgentRuns.remove(agent.id);
      }
    }
    final target = session.messages.lastOrNull;
    if (target == null || target.role != 'assistant' || target.isError) {
      return AgentRunNowOutcome.noReply;
    }
    final others = await _enabledPostAgents(session.id);
    if (!ref.mounted) return AgentRunNowOutcome.busy;
    // First of its type, so its engine runs on this agent.
    final postAgents = [
      agent,
      for (final other in others)
        if (other.resultType != agent.resultType) other,
    ];
    final pipeline = _agentPipeline();
    switch (agent.resultType) {
      case AgentResultType.textRewrite:
        await pipeline.rerunCleaner(
          sessionId: session.id,
          messageId: target.id,
          postAgents: postAgents,
        );
      case AgentResultType.ledgerUpdate:
        await pipeline.rerunTracker(
          sessionId: session.id,
          messageId: target.id,
          postAgents: postAgents,
        );
    }
    // The status card over the chat already told how it went.
    return AgentRunNowOutcome.shown;
  }

  /// The open chat, when agents may run in it outside a turn.
  ChatSession? _idleSessionForAgents() {
    if (!ref.mounted) return null;
    final current = state.value;
    final session = current?.session;
    if (current == null ||
        session == null ||
        current.isGenerating ||
        current.isPostGenRunning ||
        agentsOffInSession(session.sessionVars)) {
      return null;
    }
    return session;
  }

  Future<List<AgentDefinition>> _enabledPostAgents(String sessionId) async {
    final library = await ref.read(agentLibraryProvider.future);
    final bindings = await ref.read(agentBindingRepoProvider).getAll();
    return [
      for (final agent in agentsEnabledFor(
        library,
        bindings,
        charId: arg,
        sessionId: sessionId,
      ))
        if (agent.phase == AgentPhase.postProcessing) agent,
    ];
  }

  GenerationPipeline _agentPipeline() => GenerationPipeline(
    ref: ref,
    charId: arg,
    abortHandler: _abortHandler,
    setState: (s) {
      state = s;
    },
    getState: () => state,
  );

  /// Switches every agent off (or back on) in the open chat, without touching
  /// their bindings. Stored as a session variable.
  Future<void> setAgentsOff(bool off) async {
    final session = state.value?.session;
    if (session == null) return;
    final updated = await ref.read(chatRepoProvider).updateSessionVarsJson(
      session.id,
      (vars) {
        final next = Map<String, dynamic>.from(vars);
        if (off) {
          next[agentsOffSessionVar] = '1';
        } else {
          next.remove(agentsOffSessionVar);
        }
        return next;
      },
    );
    if (!ref.mounted) return;
    final current = state.value;
    if (current?.session?.id != session.id) return;
    final latest = current!.session!.copyWith(
      sessionVars: {
        for (final entry in updated.entries) entry.key: '${entry.value}',
      },
    );
    ChatSessionService.updateCache(latest);
    state = AsyncData(current.copyWith(session: latest));
  }
}
