import 'package:dio/dio.dart';

import '../../../../core/models/character.dart';
import '../../../../core/models/chat_message.dart';
import '../../../../core/models/persona.dart';
import '../../../../core/llm/prompt/main_model_context_snapshot.dart';
import '../../models/block_config.dart';
import '../../models/extension_preset.dart';
import '../../models/info_block.dart';

class BlockContext {
  final String charId;
  final String sessionId;
  final String messageId;
  final int swipeId;
  final int agentSwipeId;
  final List<ChatMessage> messages;
  final BlockConfig blockConfig;
  final ExtensionPreset? preset;
  final Character character;
  final Persona? persona;
  final String? previousOutput;
  final CancelToken cancelToken;
  final String placeholderId;
  final InfoBlock placeholder;
  final MainModelContextSnapshot? mainModelContextSnapshot;

  /// The blocks this one shares its request with (see `blockGroups`), itself
  /// included; empty when it asks alone.
  final List<BlockConfig> group;

  /// What the block's row held before this run cleared it, when the run
  /// reuses an existing row (a manual regenerate). Empty for a first run.
  ///
  /// The pictures it carries are handed on to the new content, so a
  /// regenerate adds to the block's image switcher instead of orphaning every
  /// earlier file (issue #839).
  final String previousContent;

  /// The finished result this run replaces. It comes back when the run fails
  /// or is stopped. Null for a first run and after one that failed.
  final InfoBlock? previousResult;

  const BlockContext({
    required this.charId,
    required this.sessionId,
    required this.messageId,
    required this.swipeId,
    this.agentSwipeId = -1,
    required this.messages,
    required this.blockConfig,
    required this.preset,
    required this.character,
    required this.persona,
    required this.previousOutput,
    required this.cancelToken,
    required this.placeholderId,
    required this.placeholder,
    this.mainModelContextSnapshot,
    this.group = const [],
    this.previousContent = '',
    this.previousResult,
  });
}
