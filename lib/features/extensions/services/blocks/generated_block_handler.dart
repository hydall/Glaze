import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/repositories/info_blocks_repository.dart';
import '../../../../core/state/active_selection_provider.dart';
import '../../../chat/bridge/chat_webview_environment.dart'
    show chatWebViewResolveLocalFileUrl;
import '../../../chat/chat_provider.dart';
import '../../../image_gen/image_appearance_note.dart';
import '../../../image_gen/image_gen_provider.dart';
import '../../../image_gen/services/image_tag_markup.dart';
import '../../models/block_config.dart';
import '../../models/block_modes.dart';
import '../../models/block_run_status.dart';
import '../../models/info_block.dart';
import '../../providers/info_blocks_provider.dart';
import '../info_block_service.dart';
import '../macro_expander.dart';
import '../panel_host_service.dart';
import 'block_context.dart';
import 'block_prompt_regex.dart';
import 'block_handler.dart';
import 'block_image_cancels.dart';
import 'block_image_renderer.dart';

/// The key the interactive panel of block [blockId] is opened under: one panel
/// per block and message, replaced on every run.
String panelKeyFor(String blockId) => 'ext-block:$blockId';

/// Runs a [BlockType.generated] block: everything that produces content for
/// the reader rather than executing code.
///
/// This one handler replaced three that differed only in what they did with
/// the reply — the infoblock's card, the image block's picture, the
/// interactive block's iframe. Each of those is now a step every generated
/// block goes through, skipped when the block gives it nothing to do:
///
/// 1. the content is generated, or taken from [BlockConfig.staticContent]
///    when [BlockConfig.source] says the block carries its own;
/// 2. any image tag in it is drawn, by the same pipeline a chat message uses;
/// 3. the result is shown as [BlockConfig.render] asks — a card, or a
///    sandboxed panel.
///
/// So an infoblock that happens to ask for a picture gets one, and a panel
/// whose markup is written by hand needs no model. Neither was expressible
/// while the three were separate types.
class GeneratedBlockHandler implements BlockHandler {
  const GeneratedBlockHandler({
    required this.ref,
    required this.repo,
    required this.markBlockError,
    required this.refreshPanelForMessage,
    required this.makeStreamHandler,
    required this.publishStreamingBlockContent,
  });

  final Ref ref;
  final InfoBlocksRepository repo;
  final BlockErrorMarker markBlockError;
  final PanelRefresher refreshPanelForMessage;
  final StreamHandlerFactory makeStreamHandler;
  final StreamingBlockPublisher publishStreamingBlockContent;

  @override
  Future<InfoBlock?> handle(BlockContext context) async {
    final cancels = ref.read(blockImageCancelsProvider);
    final imageToken = cancels.start(
      messageId: context.messageId,
      blockId: context.blockConfig.id,
      runToken: context.cancelToken,
    );
    try {
      return await _run(context, imageToken);
    } finally {
      cancels.finish(imageToken);
    }
  }

  Future<InfoBlock?> _run(BlockContext context, CancelToken imageToken) async {
    if (context.cancelToken.isCancelled) return _stopped(context);

    final blockConfig = context.blockConfig;

    String content;
    var described = const <String>[];
    if (blockConfig.source == BlockSource.carried) {
      final carried = blockConfig.staticContent.trim();
      // Nothing to show. Finishing empty rather than erroring keeps an
      // unconfigured block out of the reader's way.
      if (carried.isEmpty) return _finishEmpty(context);
      content = carried;
    } else {
      if (blockConfig.prompt.trim().isEmpty) return _finishEmpty(context);
      described = await _describedPeople(context);
      final generated = await ref
          .read(infoBlockServiceProvider)
          .generateSingleBlockContent(
            sessionId: context.sessionId,
            messageId: context.messageId,
            messages: context.messages,
            blockConfig: blockConfig,
            character: context.character,
            persona: context.persona?.name,
            personaPrompt: context.persona?.prompt,
            previousOutput: context.previousOutput,
            sessionVars:
                ref
                    .read(chatProvider(context.charId))
                    .value
                    ?.session
                    ?.sessionVars ??
                const {},
            globalVars: ref.read(globalVarsProvider),
            contextPolicy: blockConfig.contextPolicy,
            mainModelContextSnapshot: context.mainModelContextSnapshot,
            personaModel: context.persona,
            preset: context.preset,
            swipeId: context.swipeId,
            cancelToken: context.cancelToken,
            group: context.group,
            // A shared request streams the whole group's reply, which is no
            // one block's content.
            onStreamUpdate: context.group.length > 1
                ? null
                : makeStreamHandler(
                    blockConfig: blockConfig,
                    charId: context.charId,
                    sessionId: context.sessionId,
                    messageId: context.messageId,
                    placeholder: context.placeholder,
                  ),
          );

      if (context.cancelToken.isCancelled) return _stopped(context);

      if (generated.error != null) {
        return markBlockError(context: context, errorMessage: generated.error!);
      }
      final text = generated.content;
      if (text == null || text.isEmpty) {
        return markBlockError(
          context: context,
          errorMessage: 'Generation produced empty content',
        );
      }
      content = text;
      _publish(context, content);
    }

    // The original extension's `apply_regex`: after the block's reply is
    // extracted, run it through the user's regex rules and store the result.
    // It calls ST's `getRegexedString(content, AI_OUTPUT, { depth: 0,
    // isPrompt: true })`, so the pass is the prompt one, at depth 0, before the
    // content is stored and shown.
    if (blockConfig.applyRegex) {
      content = await _applyBlockRegexes(context, content);
    }

    content = ImageTagMarkup.markLooks(content, described);

    // A regenerate starts from new content; the pictures the block already
    // had stay reachable through its switcher instead of being orphaned.
    content = ImageTagMarkup.carryImagesFrom(content, context.previousContent);

    // Pictures, if the content asks for any. A block with no image tag never
    // touches the image pipeline, so this costs an ordinary infoblock nothing.
    content = await BlockImageRenderer(
      ref: ref,
      repo: repo,
      publishStreamingBlockContent: publishStreamingBlockContent,
    ).render(context: context, sourceContent: content, imageToken: imageToken);

    // Stopped while drawing: the text is already written, so it stays.
    if (context.cancelToken.isCancelled) return _stopped(context, content);

    if (blockConfig.render == BlockRender.panel) {
      final opened = await _openPanel(context, content);
      if (!opened) {
        return markBlockError(
          context: context,
          errorMessage:
              'Interactive panel host did not open a panel (no chat bridge?)',
        );
      }
    }

    return _finish(context, content);
  }

  /// The people whose saved appearance goes to the block's model, see
  /// [imageAppearanceNote].
  Future<List<String>> _describedPeople(BlockContext context) async {
    final config = context.blockConfig;
    if (!asksForImageTag('${config.prompt}${config.template}')) return const [];
    return imageAppearanceIds(
      await ref.read(imageGenSettingsProvider.future),
      character: context.character,
      persona: context.persona,
    );
  }

  Future<String> _applyBlockRegexes(BlockContext context, String content) =>
      applyExtBlockPromptRegexes(
        ref,
        charId: context.charId,
        character: context.character,
        persona: context.persona,
        content: content,
      );

  /// Hands the block's markup to the sandboxed iframe host.
  ///
  /// Macros are expanded here rather than at render time: the panel's HTML
  /// goes straight into the iframe and never passes the panel builder, so
  /// `{{char}}` inside it used to reach the reader literally.
  ///
  /// Image paths are stored relative to the data root, which means nothing
  /// inside the `srcdoc` frame, so they are turned into URLs the page can load
  /// first, the same way the card does (issue #839). The panel is keyed by the
  /// block, so a new run replaces the panel of the previous one instead of
  /// stacking another under it.
  Future<bool> _openPanel(BlockContext context, String html) async {
    final expanded = ImageTagMarkup.rewriteResultPaths(
      expand(
        html,
        MacroContext(
          character: context.character,
          persona: context.persona?.name,
          personaDescription: context.persona?.prompt,
        ),
      ),
      (path) => chatWebViewResolveLocalFileUrl(path) ?? path,
    );
    final opened = await ref
        .read(panelHostServiceProvider)
        .openPanel(
          charId: context.charId,
          messageId: context.messageId,
          html: expanded,
          options: {
            'title': context.blockConfig.name,
            'minHeight': context.blockConfig.panelMinHeight,
            'key': panelKeyFor(context.blockConfig.id),
          },
        );
    return opened != null;
  }

  void _publish(BlockContext context, String content) {
    publishStreamingBlockContent(
      charId: context.charId,
      sessionId: context.sessionId,
      messageId: context.messageId,
      placeholder: context.placeholder,
      content: content,
      force: true,
    );
  }

  Future<InfoBlock> _finish(BlockContext context, String content) async {
    await repo.updateContent(context.placeholderId, content);
    await repo.updateStatus(context.placeholderId, BlockRunStatus.done);
    return _settle(
      context,
      context.placeholder.copyWith(
        content: content,
        status: BlockRunStatus.done,
      ),
    );
  }

  Future<InfoBlock> _finishEmpty(BlockContext context) async {
    await repo.updateStatus(context.placeholderId, BlockRunStatus.done);
    return _settle(
      context,
      context.placeholder.copyWith(status: BlockRunStatus.done),
    );
  }

  Future<InfoBlock> _stopped(BlockContext context, [String? content]) async {
    if (content != null) {
      await repo.updateContent(context.placeholderId, content);
    }
    await repo.updateStatus(context.placeholderId, BlockRunStatus.stopped);
    return _settle(
      context,
      context.placeholder.copyWith(
        content: content ?? context.placeholder.content,
        status: BlockRunStatus.stopped,
      ),
    );
  }

  Future<InfoBlock> _settle(BlockContext context, InfoBlock block) async {
    ref
        .read(infoBlocksProvider(context.sessionId).notifier)
        .addOrReplace(block);
    refreshPanelForMessage(
      context.charId,
      context.sessionId,
      context.messageId,
      context.swipeId,
      context.agentSwipeId,
    );
    return block;
  }
}
