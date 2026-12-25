import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/llm/macro_engine.dart';
import '../../../../core/llm/post_gen_engine_config.dart';
import '../../../../core/llm/st_macro_values_builder.dart';
import '../../../../core/models/character.dart';
import '../../../../core/models/chat_message.dart';
import '../../../../core/state/persona_resolution.dart';

/// The macro context of a post agent's prompt: the character, the chat's
/// persona, the answers of the turn's earlier agents (`{{agent::id}}`) and the
/// reply it works on (`{{response}}`).
MacroContext postAgentMacroContext(
  Ref ref, {
  required String charId,
  required String sessionId,
  required Character? character,
  required List<ChatMessage> messages,
  required PostGenEngineConfig config,
  required String response,
  Map<String, String> sessionVars = const {},
}) {
  final persona = ref.read(
    effectivePersonaForChatProvider((charId: charId, sessionId: sessionId)),
  );
  final personaName = persona?.name.trim() ?? '';
  return MacroContext(
    charName: character?.name ?? '',
    charDescription: character?.description,
    charScenario: character?.scenario,
    charPersonality: character?.personality,
    charMesExample: character?.mesExample,
    userName: personaName.isNotEmpty
        ? persona!.name
        : _personaNameIn(messages) ?? 'User',
    personaPrompt: persona?.prompt,
    macroName: character?.macroName,
    sessionVars: sessionVars,
    charId: charId,
    sessionId: sessionId,
    extBlocks: agentMacroValues(config.agentOutputs, response: response),
    st: character == null
        ? const StMacroValues()
        : stMacroValuesFor(
            character: character,
            history: messages,
            apiConfig: config.activeApiConfig,
          ),
  );
}

/// The name the user last wrote under, for a chat whose persona is gone.
String? _personaNameIn(List<ChatMessage> messages) {
  for (final message in messages.reversed) {
    final name = message.personaName?.trim();
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}
