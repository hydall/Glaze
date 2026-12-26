import '../models/chat_message.dart';
import '../models/preset.dart';

/// Depth of every message for the "Min / Max Depth" of a regex script: how many
/// messages stand after it, the newest being 0.
///
/// Counted as SillyTavern does for the chat display, leaving hidden messages
/// out. A hidden message gets the depth it would have if it were shown.
Map<String, int> regexDisplayDepths(List<ChatMessage> messages) {
  final depths = <String, int>{};
  var after = 0;
  for (final message in messages.reversed) {
    depths[message.id] = after;
    if (!message.isHidden) after++;
  }
  return depths;
}

extension RegexDepth on PresetRegex {
  bool get hasDepthLimits => minDepth != null || maxDepth != null;

  bool runsAtDepth(int depth) =>
      depth >= (minDepth ?? depth) && depth <= (maxDepth ?? depth);
}

/// Whether moving from depth [a] to [b] changes which of [scripts] run.
bool regexScriptsChangeWithDepth(List<PresetRegex> scripts, int a, int b) =>
    a != b &&
    scripts.any((script) => script.runsAtDepth(a) != script.runsAtDepth(b));
