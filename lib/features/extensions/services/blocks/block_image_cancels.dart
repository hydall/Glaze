import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final blockImageCancelsProvider = Provider<BlockImageCancels>(
  (ref) => BlockImageCancels(),
);

/// The cancel tokens of the pictures of running blocks.
///
/// A block's run has a token of its own, shared with the rest of its chain.
/// Cancelling only the picture must leave that one alone: the block keeps the
/// text it already has and the chain goes on. So the drawing gets a second
/// token, which also follows the run's — stopping the run stops the picture.
class BlockImageCancels {
  final Map<CancelToken, ({String messageId, String blockId})> _active = {};

  /// A token for the pictures of [blockId] under [messageId]. Hand it back to
  /// [finish] when the block is done with them.
  CancelToken start({
    required String messageId,
    required String blockId,
    required CancelToken runToken,
  }) {
    final token = CancelToken();
    _active[token] = (messageId: messageId, blockId: blockId);
    if (runToken.isCancelled) {
      token.cancel();
    } else {
      runToken.whenCancel.then((_) {
        if (!token.isCancelled) token.cancel();
      });
    }
    return token;
  }

  void finish(CancelToken token) => _active.remove(token);

  /// Cancels the pictures of [blockId] under [messageId], drawn now or still
  /// to be drawn by the run under way.
  void cancel({required String messageId, required String blockId}) {
    final target = (messageId: messageId, blockId: blockId);
    for (final entry in _active.entries.toList()) {
      if (entry.value == target && !entry.key.isCancelled) entry.key.cancel();
    }
  }
}
