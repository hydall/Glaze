import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/display_regex_worker.dart';
import 'package:glaze_flutter/core/llm/regex_depth.dart';
import 'package:glaze_flutter/core/llm/regex_service.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/core/models/preset.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_bridge_controller.dart';
import 'package:glaze_flutter/features/chat/widgets/chat_message_sync.dart';

/// A preset's "cleaner" cuts tracker blocks out of old messages only, and a
/// second script turns the block of a recent message into a card. The display
/// ignored the depth, so the cleaner emptied every message first and no card
/// was ever shown.
const _cleaner = PresetRegex(
  id: 'cleaner',
  name: 'cleaner',
  regex: r'\[HUD\][\s\S]*?\[/HUD\]',
  markdownOnly: true,
  promptOnly: true,
  minDepth: 2,
);
const _card = PresetRegex(
  id: 'card',
  name: 'card',
  regex: r'\[HUD\]([\s\S]*?)\[/HUD\]',
  replacement: r'<b>$1</b>',
  markdownOnly: true,
);

ChatMessage _msg(String id, {bool hidden = false}) => ChatMessage(
  id: id,
  role: 'assistant',
  content: id,
  timestamp: 1,
  isHidden: hidden,
);

class _Bridge implements ChatBridgeController {
  _Bridge(this.displayRegexes);

  @override
  final List<PresetRegex> displayRegexes;
  final List<String> updated = [];

  @override
  Future<void> updateMessage(
    ChatMessage message, {
    bool isStreamingUpdate = false,
    bool isLast = false,
  }) async => updated.add(message.id);

  @override
  Future<void> appendMessages(
    List<ChatMessage> messages, {
    int startIndex = 0,
  }) async {}

  @override
  Future<void> removeMessage(String messageId) async {}

  @override
  Future<void> setLastMessage(String? messageId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('depth counts back from the newest message, hidden ones left out', () {
    expect(
      regexDisplayDepths([
        _msg('a'),
        _msg('b', hidden: true),
        _msg('c'),
        _msg('d'),
      ]),
      {'d': 0, 'c': 1, 'b': 2, 'a': 2},
    );
  });

  test('a script limited to old messages leaves the new one alone', () async {
    const text = 'Hi [HUD]noon[/HUD]';
    final run = await DisplayRegexWorker.apply(
      const [
        DisplayRegexJob(text: text, placement: 2, depth: 2),
        DisplayRegexJob(text: text, placement: 2, depth: 0),
      ],
      const [_cleaner, _card],
      const RegexApplyContext(),
    );
    expect(run.results.map((r) => r.text), ['Hi ', 'Hi <b>noon</b>']);
  });

  Future<List<String>> sync(
    List<PresetRegex> scripts,
    List<ChatMessage> before,
    List<ChatMessage> after,
  ) async {
    final bridge = _Bridge(scripts);
    await const ChatMessageSync().sync(
      bridge: bridge,
      oldMsgs: before,
      newMsgs: after,
      visibleStartIndex: 0,
      busy: false,
      sessionSwitching: false,
    );
    return bridge.updated;
  }

  test('a message that crosses the limit is shown again', () async {
    final a = _msg('a'), b = _msg('b'), c = _msg('c');
    // Grown, shrunk, and a message hidden in between.
    expect(await sync([_cleaner, _card], [a, b], [a, b, c]), ['a']);
    expect(await sync([_cleaner, _card], [a, b, c], [a, b]), ['a']);
    expect(
      await sync([_cleaner, _card], [a, b, c], [a, _msg('b', hidden: true), c]),
      ['a', 'b'],
    );
    expect(await sync([_card], [a, b], [a, b, c]), isEmpty);
  });
}
