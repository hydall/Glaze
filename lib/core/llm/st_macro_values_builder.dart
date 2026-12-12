import '../models/api_config.dart';
import '../models/character.dart';
import '../models/chat_message.dart';
import 'st_macros.dart';

/// [StMacroValues] for a prompt built for [character] over [history] with
/// [apiConfig]: the chat log, the card fields and the model's token budget.
StMacroValues stMacroValuesFor({
  required Character character,
  List<ChatMessage> history = const [],
  ApiConfig? apiConfig,
}) {
  final maxContext = apiConfig?.contextSize;
  final maxResponse = apiConfig == null
      ? null
      : clampMaxOutputTokens(apiConfig.maxTokens, apiConfig.contextSize);
  return StMacroValues(
    chat: [
      for (final m in history)
        if (!m.isTyping)
          StChatEntry(
            role: m.role,
            text: m.content,
            swipeCount: m.swipes.length,
            swipeIndex: m.swipeId,
            hidden: m.isHidden,
            timestamp: m.timestamp,
          ),
    ],
    charPrompt: character.systemPrompt ?? '',
    charInstruction: character.postHistoryInstructions ?? '',
    charDepthPrompt: character.depthPrompt,
    creatorNotes: character.creatorNotes ?? '',
    firstMessage: character.firstMes ?? '',
    alternateGreetings: character.alternateGreetings,
    charVersion: character.characterVersion,
    mesExamplesRaw: character.mesExample ?? '',
    // Chat completion has no instruct system prompt; ST then gives the
    // card's own (`prefer_character_prompt` is on by default).
    systemPrompt: character.systemPrompt ?? '',
    model: apiConfig?.model ?? '',
    maxContext: maxContext,
    maxResponse: maxResponse,
  );
}
