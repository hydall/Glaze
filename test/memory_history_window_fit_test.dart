import 'package:flutter_test/flutter_test.dart';

import 'package:glaze_flutter/core/llm/memory_selector.dart';
import 'package:glaze_flutter/core/llm/prompt_builder.dart';
import 'package:glaze_flutter/core/models/api_config.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/memory_book.dart';
import 'package:glaze_flutter/core/models/preset.dart';

/// ~[tokens] tokens under the approximate counter (4 chars per token).
String _text(String word, int tokens) =>
    List.filled(tokens, word.padRight(3).substring(0, 3)).join(' ');

PromptPayload _payload({
  required List<ChatMessage> history,
  required MemoryEntry entry,
  required int contextSize,
}) {
  final selection = MemorySelector.select(
    MemorySelectionInput(
      entries: [entry],
      keywordMatchedTerms: {
        entry.id: const ['bridge'],
      },
      maxInjectionTokens: 5000,
      maxInjectedEntries: 1,
      vectorWeight: 0,
      recencyBoost: false,
      importanceBoost: false,
      diversityAware: false,
    ),
  );
  expect(selection.entries, hasLength(1));
  return PromptPayload(
    character: Character(id: 'c1', name: 'Alice'),
    preset: const Preset(
      id: 'p1',
      name: 'Prompt',
      blocks: [
        PresetBlock(
          id: 'chat_history',
          name: 'History',
          role: 'system',
          content: '',
        ),
      ],
    ),
    history: history,
    apiConfig: ApiConfig(
      id: 'api',
      name: 'API',
      contextSize: contextSize,
      maxTokens: 100,
    ),
    memorySelection: selection,
    memoryInjectionTarget: 'hard_block',
  );
}

void main() {
  final history = [
    ChatMessage(id: 'm1', role: 'user', content: _text('one', 400)),
    ChatMessage(id: 'm2', role: 'assistant', content: _text('two', 400)),
    ChatMessage(id: 'm3', role: 'user', content: _text('thr', 400)),
    ChatMessage(id: 'm4', role: 'assistant', content: _text('fou', 400)),
  ];

  test('a memory entry over messages the history can show does not push '
      'those messages out', () {
    // The whole chat fits on its own; with the entry beside it, it does
    // not. The entry only retells m1 and m2, so the right prompt is the
    // chat as written, not its retelling plus a cut chat.
    final entry = MemoryEntry(
      id: 'e1',
      title: 'Bridge',
      keys: const ['bridge'],
      content: _text('bri', 1200),
      messageIds: const ['m1', 'm2'],
    );
    final result = buildPrompt(
      _payload(history: history, entry: entry, contextSize: 2200),
    );

    expect(result.breakdown.visibleMessageIds, {'m1', 'm2', 'm3', 'm4'});
    expect(result.messages.where((m) => m.blockId == 'memory'), isEmpty);
    expect(result.breakdown.memoryTokens, 0);
  });

  test('memory still takes the room once its messages are cut anyway', () {
    // Too small for the chat alone: m1 and m2 drop out whatever memory
    // does, so their retelling belongs in the prompt and is counted.
    final entry = MemoryEntry(
      id: 'e1',
      title: 'Bridge',
      keys: const ['bridge'],
      content: _text('bri', 300),
      messageIds: const ['m1', 'm2'],
    );
    final result = buildPrompt(
      _payload(history: history, entry: entry, contextSize: 1400),
    );

    expect(result.breakdown.visibleMessageIds, {'m3', 'm4'});
    final memory = result.messages.singleWhere((m) => m.blockId == 'memory');
    expect(memory.content, contains('bri'));
    expect(result.breakdown.memoryTokens, greaterThan(300));
    expect(result.breakdown.totalTokens, lessThanOrEqualTo(1400 - 100));
  });
}
