import '../../models/agent_definition.dart';

/// Typed view of [AgentDefinition.settings] for the engines of the post
/// agents. Unknown and malformed values read as "not set".

/// `text_rewrite`: Post Clean's style rules and how much chat it reads.
class RewriteAgentSettings {
  static const bannedWordsKey = 'bannedWords';
  static const avoidKey = 'avoid';
  static const preferKey = 'prefer';
  static const historyMessagesKey = 'historyMessages';

  final String bannedWords;
  final String avoid;
  final String prefer;

  /// Null = the engine's default.
  final int? historyMessages;

  const RewriteAgentSettings({
    this.bannedWords = '',
    this.avoid = '',
    this.prefer = '',
    this.historyMessages,
  });

  static RewriteAgentSettings of(AgentDefinition agent) => RewriteAgentSettings(
    bannedWords: _text(agent, bannedWordsKey),
    avoid: _text(agent, avoidKey),
    prefer: _text(agent, preferKey),
    historyMessages: _int(agent, historyMessagesKey)?.clamp(0, 200),
  );
}

/// `card_update_proposal`: what Card Rewriter may propose and when.
class CardAgentSettings {
  static const lorebookEvolutionKey = 'lorebookEvolution';
  static const promotionThresholdKey = 'promotionThreshold';

  /// Null = the engine's default.
  final bool? lorebookEvolution;

  /// Times the story must confirm a change before it is proposed.
  final int? promotionThreshold;

  const CardAgentSettings({this.lorebookEvolution, this.promotionThreshold});

  static CardAgentSettings of(AgentDefinition agent) {
    final lorebook = agent.settings[lorebookEvolutionKey];
    return CardAgentSettings(
      lorebookEvolution: lorebook is bool ? lorebook : null,
      promotionThreshold: _int(agent, promotionThresholdKey)?.clamp(1, 20),
    );
  }
}

/// [agent] with the setting [key] replaced; null or an empty text removes it.
AgentDefinition withAgentSetting(
  AgentDefinition agent,
  String key,
  Object? value,
) {
  final settings = {...agent.settings};
  if (value == null || (value is String && value.trim().isEmpty)) {
    settings.remove(key);
  } else {
    settings[key] = value;
  }
  return agent.copyWith(settings: settings);
}

String _text(AgentDefinition agent, String key) {
  final value = agent.settings[key];
  return value is String ? value : '';
}

int? _int(AgentDefinition agent, String key) {
  final value = agent.settings[key];
  return value is num ? value.toInt() : null;
}
