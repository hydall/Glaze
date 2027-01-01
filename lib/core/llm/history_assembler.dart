import '../../features/image_gen/services/image_tag_markup.dart';
import '../models/chat_message.dart';
import 'attached_files.dart';
import 'converters/no_assistant.dart';
import 'inline_media.dart';
import 'macro_engine.dart';

class HistoryAssembler {
  final MacroContext macroCtx;

  HistoryAssembler(this.macroCtx);

  List<PromptMessage> assemble(List<ChatMessage> history) {
    if (history.isEmpty) return [];

    final messages = <PromptMessage>[];

    for (int i = 0; i < history.length; i++) {
      final msg = history[i];
      if (msg.isHidden || msg.isTyping) continue;
      // A finished image block is stored as an `<img data-iig-…>` element
      // carrying paths into this device's data root. The model has no use for
      // them, and a model that reads one writes one back — a block pointing at
      // files that were never generated (INV-IG12). It reads the tag that asked
      // for the picture instead.
      final withoutImagePaths = ImageTagMarkup.reduceBlocksToInstructions(
        msg.content,
      );
      final macroResult = replaceMacros(withoutImagePaths, macroCtx);
      final normalized = _normalizeUnderscoreEmphasis(macroResult.text);
      messages.add(
        PromptMessage(
          role: msg.role,
          content: withAttachedFiles(normalized, msg),
          reasoningContent: msg.reasoning,
          isHistory: true,
          sourceMessageId: msg.id,
          // The eye toggle on an attachment hides it from the model only —
          // the bubble keeps rendering it. Default is visible.
          imagePaths: msg.imageHidden ? const [] : msg.attachments,
        ),
      );
    }

    return messages;
  }
}

List<PromptMessage> interleaveDepthWithHistory(
  List<PromptMessage> historyMsgs,
  List<PromptMessage> depthBlocks,
) {
  if (depthBlocks.isEmpty) return historyMsgs;

  final result = <PromptMessage>[];

  final deepBlocks = depthBlocks.where(
    (b) => (b.depth ?? 0) > historyMsgs.length,
  );
  result.addAll(deepBlocks);

  for (int i = 0; i <= historyMsgs.length; i++) {
    final currentDepth = historyMsgs.length - i;
    final blocksAtDepth = depthBlocks.where(
      (b) => (b.depth ?? 0) == currentDepth,
    );
    result.addAll(blocksAtDepth);

    if (i < historyMsgs.length) {
      result.add(historyMsgs[i]);
    }
  }

  return result;
}

/// Continue mode: drop a system turn immediately after the assistant reply
/// being extended, ahead of every preset block that follows `chat_history`.
/// Returns [assembledHistory] unchanged when no instruction is set (every
/// non-continue path) or when the window carries no history message.
///
/// The instruction lands after the last `isHistory` message rather than at the
/// end of the assembled window so depth-0 injections stay *after* it — the
/// model must read "extend the reply above" while that reply is still the
/// nearest turn. See `docs/INVARIANTS.md` INV-CM3.
List<PromptMessage> insertContinueInstruction(
  List<PromptMessage> assembledHistory,
  String? continueInstruction,
) {
  final instruction = continueInstruction?.trim();
  if (instruction == null || instruction.isEmpty) return assembledHistory;
  // `sourceMessageId` is the second half of the anchor: Studio's history
  // limiter rebuilds each message and drops `isHistory`, but every assembled
  // chat message keeps the id it came from, while depth-anchored preset blocks
  // never carry one.
  final lastHistoryIndex = assembledHistory.lastIndexWhere(
    (message) => message.isHistory || message.sourceMessageId != null,
  );
  if (lastHistoryIndex < 0) return assembledHistory;
  return [
    ...assembledHistory.sublist(0, lastHistoryIndex + 1),
    PromptMessage(
      role: 'system',
      content: instruction,
      blockId: 'continue_instruction',
      blockName: 'Continue',
    ),
    ...assembledHistory.sublist(lastHistoryIndex + 1),
  ];
}

class PromptMessage {
  final String role;
  final String content;
  final String? blockId;
  final int? depth;
  final bool isHistory;
  final bool isDepth;
  final bool isLorebook;
  final bool isSummary;
  final String? blockName;
  final String? sourceMessageId;
  final String? reasoningContent;

  /// Every attachment carried by the message, in the order they were
  /// attached. A message can hold several (the composer takes up to
  /// [maxMessageAttachments]), and each becomes its own `image_url` content
  /// part.
  final List<String> imagePaths;
  final bool sendEmptyBlock;

  const PromptMessage({
    required this.role,
    required this.content,
    this.blockId,
    this.depth,
    this.isHistory = false,
    this.isDepth = false,
    this.isLorebook = false,
    this.isSummary = false,
    this.blockName,
    this.sourceMessageId,
    this.reasoningContent,
    this.imagePaths = const [],
    this.sendEmptyBlock = false,
  });

  bool get hasImage => imagePaths.any((path) => path.isNotEmpty);

  /// The first attachment, for the callers that only ever show one.
  String? get imagePath {
    for (final path in imagePaths) {
      if (path.isNotEmpty) return path;
    }
    return null;
  }

  /// The request shape. Base64 media inlined in the text is replaced by a
  /// placeholder: the model cannot see it, and `estimateTokens` — which the
  /// context budget trims by — does not count it either.
  Map<String, dynamic> toApiMap() {
    final text = stripInlineMedia(content);
    if (!hasImage) return {'role': role, 'content': text};
    return {
      'role': role,
      'content': [
        if (text.isNotEmpty) {'type': 'text', 'text': text},
        for (final path in imagePaths)
          if (path.isNotEmpty)
            {
              'type': 'image_url',
              'image_url': {'url': path},
            },
      ],
    };
  }

  Map<String, dynamic> toJson() => {
    'role': role,
    'content': content,
    'blockId': blockId,
    'depth': depth,
    'isHistory': isHistory,
    'isDepth': isDepth,
    'isLorebook': isLorebook,
    'isSummary': isSummary,
    'blockName': blockName,
    'sourceMessageId': sourceMessageId,
    'reasoningContent': reasoningContent,
    'imagePaths': imagePaths,
    'sendEmptyBlock': sendEmptyBlock,
  };

  factory PromptMessage.fromJson(Map<String, dynamic> json) => PromptMessage(
    role: json['role'] as String,
    content: json['content'] as String,
    blockId: json['blockId'] as String?,
    depth: json['depth'] as int?,
    isHistory: json['isHistory'] as bool? ?? false,
    isDepth: json['isDepth'] as bool? ?? false,
    isLorebook: json['isLorebook'] as bool? ?? false,
    isSummary: json['isSummary'] as bool? ?? false,
    blockName: json['blockName'] as String?,
    sourceMessageId: json['sourceMessageId'] as String?,
    reasoningContent: json['reasoningContent'] as String?,
    imagePaths: _imagePathsFromJson(json),
    sendEmptyBlock: json['sendEmptyBlock'] as bool? ?? false,
  );
}

/// Reads the attachment list off a prompt-isolate payload.
///
/// `imagePath` is what a pre-multi-attach payload carries. Payloads are built
/// and read in the same run, so that shape only matters while a build straddles
/// the change — but a dropped attachment there is a request sent without the
/// picture the user attached, so it is read anyway.
List<String> _imagePathsFromJson(Map<String, dynamic> json) {
  final paths = json['imagePaths'];
  if (paths is List) return paths.whereType<String>().toList();
  final single = json['imagePath'];
  return single is String && single.isNotEmpty ? [single] : const [];
}

/// The provider-bound message list for a built prompt.
///
/// [noAssistant] — `NoAssistantOptions.of(apiConfig)` — reshapes the prompt
/// for NoAssistant mode first, so every caller that turns a chat prompt into
/// a request (and the hash the lorebook manifest records of it) agrees on the
/// same messages.
List<Map<String, dynamic>> buildApiMessages(
  List<PromptMessage> messages, {
  int reasoningHistoryCount = 0,
  NoAssistantOptions? noAssistant,
}) {
  if (noAssistant != null) messages = applyNoAssistant(messages, noAssistant);
  final included = messages
      .where(
        (message) =>
            message.content.trim().isNotEmpty ||
            message.hasImage ||
            message.sendEmptyBlock,
      )
      .toList();
  final result = included.map((message) => message.toApiMap()).toList();
  if (reasoningHistoryCount == 0 || reasoningHistoryCount < -1) return result;

  final includeAll = reasoningHistoryCount == -1;
  var remaining = reasoningHistoryCount;
  for (
    var i = included.length - 1;
    i >= 0 && (includeAll || remaining > 0);
    i--
  ) {
    final message = included[i];
    if (message.role != 'assistant') continue;
    final reasoning = message.reasoningContent?.trim();
    if (reasoning?.isNotEmpty == true) {
      result[i]['reasoning_content'] = reasoning;
      if (!includeAll) remaining--;
    }
  }
  return result;
}

String _normalizeUnderscoreEmphasis(String text) {
  var result = text;
  result = result.replaceAllMapped(
    RegExp(r'(?<!\w)__(?!\s)(.+?)(?<!\s)__(?!\w)'),
    (m) => '**${m[1]}**',
  );
  result = result.replaceAllMapped(
    RegExp(r'(?<!\w|_)_(?!\s)(.+?)(?<!\s)_(?!\w|_)'),
    (m) => '*${m[1]}*',
  );
  return result;
}
