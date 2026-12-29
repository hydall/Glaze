import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/repositories/info_blocks_repository.dart';
import '../../../../core/utils/id_generator.dart';
import '../../../../shared/widgets/glaze_toast.dart';
import '../../models/block_config.dart';
import '../../models/block_run_status.dart';
import '../../models/info_block.dart';
import '../../providers/info_blocks_provider.dart';
import 'block_context.dart';

/// Renders the failure text for the block panel. [message] is already the
/// user-facing string produced by the shared `formatError()` — the same
/// wording the chat shows for a failed generation — so this only escapes it,
/// localizes the label, and keeps the line break `formatError` puts before a
/// provider message as a `<br>`.
String formatBlockErrorContent(String message) {
  final escaped = message
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('\r\n', '\n')
      .replaceAll('\n', '<br>');
  return '<p class="ext-block-error">'
      '<strong>${'error_label'.tr()}:</strong> $escaped</p>';
}

typedef BlockPanelRefresh =
    void Function(
      String charId,
      String sessionId,
      String messageId,
      int swipeId,
      int agentSwipeId,
    );

class PreparedBlockRun {
  const PreparedBlockRun({
    required this.placeholderId,
    required this.placeholder,
    this.previousContent = '',
    this.previousResult,
  });

  final String placeholderId;
  final InfoBlock placeholder;

  /// The reused row's content before it was cleared; empty for a new row.
  final String previousContent;

  /// The reused row as it was, when it held a finished result.
  final InfoBlock? previousResult;
}

class BlockStatusTracker {
  const BlockStatusTracker({
    required this.ref,
    required this.repo,
    required this.refreshPanelForMessage,
  });

  final Ref ref;
  final InfoBlocksRepository repo;
  final BlockPanelRefresh refreshPanelForMessage;

  Future<PreparedBlockRun> prepare({
    required String charId,
    required String sessionId,
    required String messageId,
    required int swipeId,
    required int agentSwipeId,
    required BlockConfig blockConfig,
    String? reuseBlockId,
  }) async {
    if (reuseBlockId != null) {
      return _prepareReuse(
        charId: charId,
        sessionId: sessionId,
        messageId: messageId,
        swipeId: swipeId,
        agentSwipeId: agentSwipeId,
        blockConfig: blockConfig,
        reuseBlockId: reuseBlockId,
      );
    }
    return _prepareNew(
      sessionId: sessionId,
      messageId: messageId,
      swipeId: swipeId,
      agentSwipeId: agentSwipeId,
      blockConfig: blockConfig,
    );
  }

  Future<InfoBlock> markError({
    required BlockContext context,
    required String errorMessage,
  }) async {
    if (context.previousResult case final previous?) {
      GlazeToast.showWithoutContext(
        '${context.blockConfig.name}: $errorMessage',
        isError: true,
        duration: 4000,
      );
      return restore(context.charId, previous);
    }
    return markErrorForPlaceholder(
      charId: context.charId,
      sessionId: context.sessionId,
      messageId: context.messageId,
      placeholderId: context.placeholderId,
      placeholder: context.placeholder,
      errorMessage: errorMessage,
    );
  }

  /// Puts back the result a failed or stopped run has cleared: the pictures in
  /// it would be lost with it.
  Future<InfoBlock> restore(String charId, InfoBlock previous) async {
    await repo.updateContent(previous.id, previous.content);
    await repo.updateStatus(previous.id, previous.status);
    ref
        .read(infoBlocksProvider(previous.sessionId).notifier)
        .addOrReplace(previous);
    refreshPanelForMessage(
      charId,
      previous.sessionId,
      previous.messageId,
      previous.swipeId,
      previous.agentSwipeId,
    );
    return previous;
  }

  Future<InfoBlock> markErrorForPlaceholder({
    required String charId,
    required String sessionId,
    required String messageId,
    required String placeholderId,
    required InfoBlock placeholder,
    required String errorMessage,
  }) async {
    final content = formatBlockErrorContent(errorMessage);
    await repo.updateContent(placeholderId, content);
    await repo.updateStatus(placeholderId, BlockRunStatus.error);
    final errored = placeholder.copyWith(
      content: content,
      status: BlockRunStatus.error,
    );
    ref.read(infoBlocksProvider(sessionId).notifier).addOrReplace(errored);
    refreshPanelForMessage(
      charId,
      sessionId,
      messageId,
      placeholder.swipeId,
      placeholder.agentSwipeId,
    );
    return errored;
  }

  Future<InfoBlock> markStoppedForPlaceholder({
    required String charId,
    required String sessionId,
    required String messageId,
    required String placeholderId,
    required InfoBlock placeholder,
  }) async {
    await repo.updateStatus(placeholderId, BlockRunStatus.stopped);
    final stopped = placeholder.copyWith(status: BlockRunStatus.stopped);
    ref.read(infoBlocksProvider(sessionId).notifier).addOrReplace(stopped);
    refreshPanelForMessage(
      charId,
      sessionId,
      messageId,
      placeholder.swipeId,
      placeholder.agentSwipeId,
    );
    return stopped;
  }

  Future<String?> dedupeForConfig({
    required String sessionId,
    required String messageId,
    required int swipeId,
    required int agentSwipeId,
    required String blockId,
  }) async {
    final existing = await repo.getByMessageId(
      sessionId,
      messageId,
      swipeId: swipeId,
      agentSwipeId: agentSwipeId,
    );
    final matching = existing.where((b) => b.blockId == blockId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (matching.isEmpty) return null;
    final keep = matching.first;
    for (final dup in matching.skip(1)) {
      await repo.deleteInfoBlock(dup.id);
      await ref.read(infoBlocksProvider(sessionId).notifier).delete(dup.id);
    }
    return keep.id;
  }

  Future<PreparedBlockRun> _prepareReuse({
    required String charId,
    required String sessionId,
    required String messageId,
    required int swipeId,
    required int agentSwipeId,
    required BlockConfig blockConfig,
    required String reuseBlockId,
  }) async {
    final existing = await repo.getByMessageId(
      sessionId,
      messageId,
      swipeId: swipeId,
      agentSwipeId: agentSwipeId,
    );
    final row = existing.where((b) => b.id == reuseBlockId).firstOrNull;
    final placeholder =
        (row ??
                InfoBlock(
                  id: reuseBlockId,
                  sessionId: sessionId,
                  messageId: messageId,
                  swipeId: swipeId,
                  agentSwipeId: agentSwipeId,
                  blockId: blockConfig.id,
                  blockName: blockConfig.name,
                  blockType: blockConfig.type.name,
                  content: '',
                  createdAt: DateTime.now().millisecondsSinceEpoch,
                  order: blockConfig.order,
                  status: BlockRunStatus.running,
                ))
            .copyWith(content: '', status: BlockRunStatus.running);
    await repo.updateContent(reuseBlockId, '');
    await repo.updateStatus(reuseBlockId, BlockRunStatus.running);
    ref.read(infoBlocksProvider(sessionId).notifier).addOrReplace(placeholder);
    refreshPanelForMessage(
      charId,
      sessionId,
      messageId,
      placeholder.swipeId,
      placeholder.agentSwipeId,
    );
    return PreparedBlockRun(
      placeholderId: reuseBlockId,
      placeholder: placeholder,
      previousContent: row?.content ?? '',
      previousResult:
          row != null &&
              row.content.isNotEmpty &&
              row.status == BlockRunStatus.done
          ? row
          : null,
    );
  }

  Future<PreparedBlockRun> _prepareNew({
    required String sessionId,
    required String messageId,
    required int swipeId,
    required int agentSwipeId,
    required BlockConfig blockConfig,
  }) async {
    final placeholderId = generateId();
    final placeholder = InfoBlock(
      id: placeholderId,
      sessionId: sessionId,
      messageId: messageId,
      swipeId: swipeId,
      agentSwipeId: agentSwipeId,
      blockId: blockConfig.id,
      blockName: blockConfig.name,
      blockType: blockConfig.type.name,
      content: '',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      order: blockConfig.order,
      status: BlockRunStatus.running,
    );
    await repo.insert(placeholder);
    ref.read(infoBlocksProvider(sessionId).notifier).addOrReplace(placeholder);
    return PreparedBlockRun(
      placeholderId: placeholderId,
      placeholder: placeholder,
    );
  }
}
