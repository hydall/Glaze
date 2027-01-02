import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/llm/transport/llm_capture_context.dart';
import '../../../core/models/api_config.dart';
import '../../../core/models/character.dart';
import '../../../core/models/chat_message.dart';
import '../../../core/models/persona.dart';
import '../../../core/state/active_selection_provider.dart';
import '../../../core/state/db_provider.dart';
import '../../../core/utils/error_format.dart';
import '../../../core/utils/time_helpers.dart';
import '../../../shared/widgets/glaze_toast.dart';
import '../../image_gen/image_gen_models.dart';
import '../../image_gen/image_gen_provider.dart';
import '../../settings/api_list_provider.dart';
import '../../image_gen/services/image_gen_service.dart';
import '../../image_gen/services/image_tag_markup.dart';
import '../chat_session_service.dart';
import '../chat_state.dart';

/// What one image run draws with; the service is absent when image generation
/// is switched off.
typedef _ImageRunSetup = ({
  ImageGenSettings settings,
  ImageGenService? service,
  ApiConfig? apiConfig,
  Character? character,
  Persona? persona,
});

class ImageGenProcessor {
  final Ref _ref;
  final String _charId;
  final CancelToken? _cancelToken;
  final bool Function()? isCurrentOperation;
  final void Function(ChatState) _onStateUpdate;

  ImageGenProcessor({
    required this._ref,
    required this._charId,
    this._cancelToken,
    this.isCurrentOperation,
    required this._onStateUpdate,
  });

  Future<void> process(
    ChatState currentState, {
    String? targetMessageId,
  }) async {
    final session = currentState.session;
    if (session == null) return;

    final targetIdx = targetMessageId == null
        ? session.messages.length - 1
        : session.messages.indexWhere(
            (message) => message.id == targetMessageId,
          );
    if (targetIdx < 0) return;
    final targetMsg = session.messages[targetIdx];
    final stableTargetMessageId = targetMsg.id;
    final targetSwipeId = targetMsg.swipeId;
    final targetAgentSwipeId = targetMsg.agentSwipeId;
    if (targetMsg.role != 'assistant') return;

    if (!ImageTagMarkup.hasImageGenTags(targetMsg.content)) return;

    var latestSession = session;

    // Writes [content] as the outcome of a run that draws nothing.
    Future<void> settle(String content) async {
      if (content == targetMsg.content || !_ownsOperation) return;
      latestSession = _replaceMessage(
        latestSession,
        stableTargetMessageId,
        targetSwipeId,
        targetAgentSwipeId,
        content,
      );
      _onStateUpdate(currentState.copyWith(session: latestSession));
      final durable = await _persistMessageContent(
        session.id,
        stableTargetMessageId,
        targetSwipeId,
        targetAgentSwipeId,
        content,
      );
      if (durable == null) return;
      ChatSessionService.updateCache(durable);
      if (_ownsOperation) {
        _onStateUpdate(currentState.copyWith(session: durable));
      }
    }

    final _ImageRunSetup setup;
    try {
      setup = await _prepare(session);
    } catch (e) {
      // Without a card the blocks would stay pending with nothing running and
      // no way to ask for them again (INV-IG5).
      debugPrint('[IMGGEN] setup failed: $e');
      await settle(
        ImageTagMarkup.replaceAllTagsWithError(
          targetMsg.content,
          formatError(e),
        ),
      );
      return;
    }
    final imgGenSettings = setup.settings;
    if (!imgGenSettings.enabled) {
      await settle(
        ImageTagMarkup.replaceAllImageGenTagsWithDisabled(targetMsg.content),
      );
      return;
    }

    final recentContexts = _collectRecentImageContexts(session.messages);
    if (!_ownsOperation) return;

    debugPrint('[IMGGEN] → setting isGeneratingImage=true');
    _onStateUpdate(
      currentState.copyWith(session: latestSession, isGeneratingImage: true),
    );

    try {
      final updatedContent = await setup.service!.processMessageImages(
        text: targetMsg.content,
        settings: imgGenSettings,
        // No chat connection is fine: most image services have their own.
        llmEndpoint: setup.apiConfig?.endpoint ?? '',
        llmApiKey: setup.apiConfig?.apiKey ?? '',
        llmModel: setup.apiConfig?.model ?? '',
        character: setup.character,
        persona: setup.persona,
        recentImageContexts: recentContexts,
        cancelToken: _cancelToken,
        captureContext: LlmCaptureContext(
          stage: 'image.generate',
          sessionId: session.id,
          messageId: stableTargetMessageId,
        ),
        onUpdate: (updatedText) {
          // A cancellation may race an image provider's progress callback.
          // Ownership checks at the caller prevent callbacks from an old
          // operation from reaching a replacement generation.
          if (!_ownsOperation) return;
          latestSession = _replaceMessage(
            latestSession,
            stableTargetMessageId,
            targetSwipeId,
            targetAgentSwipeId,
            updatedText,
          );
          _onStateUpdate(
            currentState.copyWith(
              session: latestSession,
              isGeneratingImage: true,
            ),
          );
        },
        onError: (error) {
          debugPrint('[IMGGEN] onError: $error');
          GlazeToast.showWithoutContext(
            'Image gen: $error',
            isError: true,
            duration: 4000,
          );
        },
      );

      if (!_ownsOperation) return;

      if (_cancelToken?.isCancelled == true) {
        final cancelContent = ImageTagMarkup.replaceAllTagsWithError(
          updatedContent,
          'Cancelled by user',
        );
        latestSession = _replaceMessage(
          latestSession,
          stableTargetMessageId,
          targetSwipeId,
          targetAgentSwipeId,
          cancelContent,
        );
        final durable = await _persistMessageContent(
          session.id,
          stableTargetMessageId,
          targetSwipeId,
          targetAgentSwipeId,
          cancelContent,
        );
        if (durable != null) {
          latestSession = durable;
          ChatSessionService.updateCache(durable);
        }
        return;
      }

      latestSession = _replaceMessage(
        latestSession,
        stableTargetMessageId,
        targetSwipeId,
        targetAgentSwipeId,
        updatedContent,
      );
      final durable = await _persistMessageContent(
        session.id,
        stableTargetMessageId,
        targetSwipeId,
        targetAgentSwipeId,
        updatedContent,
      );
      if (durable != null) {
        latestSession = durable;
        ChatSessionService.updateCache(durable);
      }
    } on DioException catch (e) {
      if (!CancelToken.isCancel(e)) rethrow;
    } finally {
      // This must run even when the final repository write fails. The caller
      // accepts this update only while the originating operation still owns
      // the active generation/session.
      if (_ownsOperation) {
        _onStateUpdate(
          currentState.copyWith(
            session: latestSession,
            isGeneratingImage: false,
          ),
        );
      }
    }
  }

  /// Everything a run needs besides the message itself.
  Future<_ImageRunSetup> _prepare(ChatSession session) async {
    final settings = await _ref.read(imageGenSettingsProvider.future);
    if (!settings.enabled) {
      return (
        settings: settings,
        service: null,
        apiConfig: null,
        character: null,
        persona: null,
      );
    }
    final service = await _ref
        .read(imageGenSettingsProvider.notifier)
        .getServiceAsync();

    var apiConfig = _ref.read(activeApiConfigProvider);
    if (apiConfig == null) {
      final apiList = await _ref.read(apiListProvider.future);
      final activeId = _ref.read(activeApiPresetIdProvider);
      apiConfig =
          apiList.where((c) => c.id == activeId).firstOrNull ??
          apiList.firstOrNull;
    }

    final character = await _ref.read(characterRepoProvider).getById(_charId);
    final personas = await _ref.read(personaRepoProvider).getAll();
    final persona = getEffectivePersona(
      personas,
      _charId,
      session.id,
      _ref.read(activePersonaIdProvider),
      _ref.read(personaConnectionsProvider),
    );
    return (
      settings: settings,
      service: service,
      apiConfig: apiConfig,
      character: character,
      persona: persona,
    );
  }

  static ChatState? mergeOwnedStateUpdate({
    required ChatState? liveState,
    required ChatState update,
    required String sessionId,
    required String targetMessageId,
    required bool ownsOperation,
  }) {
    if (!ownsOperation ||
        liveState == null ||
        liveState.session?.id != sessionId ||
        update.session?.id != sessionId) {
      return null;
    }

    final liveSession = liveState.session!;
    final updatedMessage = update.session!.messages
        .where((message) => message.id == targetMessageId)
        .firstOrNull;
    final liveIndex = liveSession.messages.indexWhere(
      (message) => message.id == targetMessageId,
    );
    final mergedSession = updatedMessage == null || liveIndex < 0
        ? liveSession
        : liveSession.copyWith(
            messages: List<ChatMessage>.from(liveSession.messages)
              ..[liveIndex] = updatedMessage,
            updatedAt: update.session!.updatedAt,
          );

    return liveState.copyWith(
      session: mergedSession,
      isGeneratingImage: update.isGeneratingImage,
    );
  }

  ChatSession _replaceMessage(
    ChatSession session,
    String messageId,
    int swipeId,
    int agentSwipeId,
    String content,
  ) {
    final messageIndex = session.messages.indexWhere(
      (message) => message.id == messageId,
    );
    if (messageIndex < 0) return session;
    final newMessages = List<ChatMessage>.from(session.messages);
    newMessages[messageIndex] = replaceImageContentAt(
      newMessages[messageIndex],
      content,
      swipeId: swipeId,
      agentSwipeId: agentSwipeId,
    );
    return session.copyWith(
      messages: newMessages,
      updatedAt: currentTimestampSeconds(),
    );
  }

  Future<ChatSession?> _persistMessageContent(
    String sessionId,
    String messageId,
    int swipeId,
    int agentSwipeId,
    String content,
  ) {
    return _ref
        .read(chatRepoProvider)
        .mutateMessage(
          sessionId: sessionId,
          messageId: messageId,
          updatedAt: currentTimestampSeconds(),
          mutate: (message) => replaceImageContentAt(
            message,
            content,
            swipeId: swipeId,
            agentSwipeId: agentSwipeId,
          ),
        );
  }

  /// Rewrites the image blocks of the swipe the user is looking at.
  ///
  /// Regenerating a picture used to append a message swipe, so "regenerate
  /// this image" read as a whole new reply: the swipe counter grew and the
  /// text around the image was duplicated into the new variant. The retried
  /// blocks are reset inside the active swipe instead, which leaves the reply
  /// itself — and its swipe count — alone. An error flag left over from the
  /// failed block is cleared with them, the way the appending path did.
  static ChatMessage resetImageContentInPlace(
    ChatMessage message,
    String pendingContent,
  ) {
    final updated = replaceActiveImageContent(message, pendingContent);
    final meta = List<Map<String, dynamic>>.from(updated.swipesMeta);
    final swipeId = updated.swipeId;
    if (swipeId >= 0 && swipeId < meta.length) {
      meta[swipeId] = Map<String, dynamic>.from(meta[swipeId])
        ..remove('isError');
    }
    return updated.copyWith(swipesMeta: meta, isError: false);
  }

  static ChatMessage replaceActiveImageContent(
    ChatMessage message,
    String content,
  ) => replaceImageContentAt(
    message,
    content,
    swipeId: message.swipeId,
    agentSwipeId: message.agentSwipeId,
  );

  static ChatMessage replaceImageContentAt(
    ChatMessage message,
    String content, {
    required int swipeId,
    required int agentSwipeId,
  }) {
    final swipes = List<String>.from(message.swipes);
    if (swipeId >= 0 && swipeId < swipes.length) {
      swipes[swipeId] = content;
    }

    final meta = List<Map<String, dynamic>>.generate(
      swipes.length,
      (index) => index < message.swipesMeta.length
          ? Map<String, dynamic>.from(message.swipesMeta[index])
          : <String, dynamic>{},
    );
    final isActiveSwipe = message.swipeId == swipeId;
    var agentSwipes = isActiveSwipe
        ? List<AgentSwipe>.from(message.agentSwipes)
        : <AgentSwipe>[];
    if (!isActiveSwipe && swipeId >= 0 && swipeId < meta.length) {
      final stored = meta[swipeId]['agentSwipes'];
      if (stored is List) {
        agentSwipes = stored
            .whereType<Map<Object?, Object?>>()
            .map(
              (value) => AgentSwipe.fromJson(Map<String, dynamic>.from(value)),
            )
            .toList();
      }
    }
    if (agentSwipes.isEmpty && swipes.isNotEmpty) {
      final storedTime = swipeId >= 0 && swipeId < meta.length
          ? meta[swipeId]['time'] as String?
          : null;
      agentSwipes = [
        AgentSwipe(
          content: content,
          reasoning: message.reasoning,
          genTime: message.genTime,
          tokens: message.tokens,
          ttftMs: message.ttftMs,
          time: isActiveSwipe ? message.time : storedTime,
          studioOutputs: message.studioOutputs,
        ),
      ];
    } else if (agentSwipeId >= 0 && agentSwipeId < agentSwipes.length) {
      agentSwipes[agentSwipeId] = agentSwipes[agentSwipeId].copyWith(
        content: content,
      );
    }
    if (swipeId >= 0 && swipeId < meta.length) {
      meta[swipeId] = {
        ...meta[swipeId],
        if (agentSwipes.isNotEmpty)
          'agentSwipes': agentSwipes.map((swipe) => swipe.toJson()).toList(),
        if (agentSwipes.isNotEmpty) 'agentSwipeId': agentSwipeId,
      };
    }

    return message.copyWith(
      content: isActiveSwipe ? content : message.content,
      swipes: swipes,
      swipesMeta: meta,
      agentSwipes: isActiveSwipe ? agentSwipes : message.agentSwipes,
    );
  }

  bool get _ownsOperation =>
      isCurrentOperation?.call() ?? !(_cancelToken?.isCancelled ?? false);

  List<String> _collectRecentImageContexts(List<ChatMessage> messages) {
    final contexts = <String>[];
    for (int i = messages.length - 1; i >= 0 && contexts.length < 3; i--) {
      final paths = ImageTagMarkup.extractImageResultPaths(messages[i].content);
      contexts.addAll(paths);
    }
    return contexts;
  }
}
