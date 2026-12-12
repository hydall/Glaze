import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Outcome of the plugin `input:beforeSend` chain.
class PluginSendHookResult {
  const PluginSendHookResult({
    required this.text,
    this.cancelled = false,
    this.cancelledBy,
    this.message,
  });

  /// Text after every handler that committed an edit.
  final String text;
  final bool cancelled;
  final String? cancelledBy;
  final String? message;
}

/// A message a plugin asked to add to the prompt for one request
/// (`event.addContext` in `generation:prepare`), placed right after the chat
/// history. [role] is `system`, `user` or `assistant`.
class PluginPromptContext {
  const PluginPromptContext({
    required this.pluginId,
    required this.text,
    required this.role,
  });

  final String pluginId;
  final String text;
  final String role;

  /// At most this many contexts per plugin for one request.
  static const int maxPerPlugin = 8;

  /// A context's text is cut to this many characters.
  static const int maxChars = 20000;

  static const Set<String> roles = {'system', 'user', 'assistant'};
}

/// The contexts in a raw `generation:prepare` answer from the plugin pages.
/// The SDK in a plugin's frame caps them, but that frame runs the plugin's
/// own code and can answer without the SDK, so the caps are applied again
/// here: [PluginPromptContext.roles] only, non-blank text cut to
/// [PluginPromptContext.maxChars], [PluginPromptContext.maxPerPlugin] per
/// plugin.
List<PluginPromptContext> pluginContextsFrom(Object? raw) {
  if (raw is! List) return const [];
  final perPlugin = <String, int>{};
  final out = <PluginPromptContext>[];
  for (final c in raw) {
    if (c is! Map) continue;
    final text = c['text'];
    final role = c['role'];
    if (text is! String || text.trim().isEmpty) continue;
    if (role is! String || !PluginPromptContext.roles.contains(role)) continue;
    final pluginId = '${c['pluginId'] ?? ''}';
    final count = perPlugin[pluginId] ?? 0;
    if (count >= PluginPromptContext.maxPerPlugin) continue;
    perPlugin[pluginId] = count + 1;
    out.add(
      PluginPromptContext(
        pluginId: pluginId,
        text: text.length > PluginPromptContext.maxChars
            ? text.substring(0, PluginPromptContext.maxChars)
            : text,
        role: role,
      ),
    );
  }
  return out;
}

/// Outcome of the plugin `generation:prepare` chain: the latest user text
/// after every handler, and the messages they added after the history.
class PluginPrepareResult {
  const PluginPrepareResult({required this.text, this.contexts = const []});

  final String text;
  final List<PluginPromptContext> contexts;
}

/// Outcome of running the plugin file handlers on an attached file: the text
/// to insert, or why there is none ([handled] is false when no handler took
/// the file).
class PluginFileExtraction {
  const PluginFileExtraction({this.content, this.handled = true, this.error});

  final String? content;
  final bool handled;
  final String? error;
}

/// What the chat pipeline may ask of the plugins running in one chat.
///
/// Implemented by the plugin runtime (`features/plugins`); the chat pipeline
/// only sees this port so it does not depend on the plugin feature.
abstract interface class PluginHookRunner {
  /// `send:before`: may rewrite or cancel the text about to be sent.
  Future<PluginSendHookResult> beforeSend(
    String text, {
    required String source,
  });

  /// `generation:prepare`: may rewrite the latest user text for this one
  /// request, and add messages after the chat history. Never persisted.
  Future<PluginPrepareResult> prepareGeneration(
    String text, {
    required String source,
    required String generationId,
  });

  /// `generation:success`: may rewrite the finished reply before it is
  /// saved. An empty result keeps [text].
  Future<String> finishGeneration(
    String text, {
    required String source,
    required String generationId,
  });

  /// Lower-case extensions the plugin file handlers accept.
  Set<String> get fileExtensions;

  /// Turns an attached file into text through the first matching handler
  /// that does not answer `unsupported_format`.
  Future<PluginFileExtraction> extractFile(String name, Uint8List bytes);

  /// Fire-and-forget notification (`send:after`, `generation:error`,
  /// `generation:cancelled`, …).
  void notify(String type, Map<String, Object?> payload);
}

/// Per-chat registry of active [PluginHookRunner]s, keyed by character id —
/// the same key the chat providers use.
class PluginHookRegistry {
  final Map<String, PluginHookRunner> _byChat = {};

  void register(String charId, PluginHookRunner runner) =>
      _byChat[charId] = runner;

  /// Identity-checked so a runtime being replaced cannot drop its successor.
  void unregister(String charId, PluginHookRunner runner) {
    if (identical(_byChat[charId], runner)) _byChat.remove(charId);
  }

  PluginHookRunner? forChat(String charId) => _byChat[charId];
}

final pluginHookRegistryProvider = Provider<PluginHookRegistry>(
  (ref) => PluginHookRegistry(),
);
