import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../core/llm/prompt/lorebook_vector_searcher.dart';
import '../../../core/llm/prompt_builder.dart';
import '../../../core/llm/prompt_inputs_collector.dart';
import '../../../core/llm/prompt_payload_builder.dart';
import '../../../core/models/chat_message.dart';
import '../../../core/plugins/plugin_hooks.dart';
import '../../extensions/services/ext_blocks_prompt_injection.dart';
import '../../extensions/services/runtime_prompt_injection_service.dart';
import '../../settings/api_list_provider.dart';

List<RuntimePromptBlock> mapRuntimePromptBlocks(
  Iterable<RuntimePromptInjection> blocks,
) => List.unmodifiable(
  blocks.map(
    (block) => RuntimePromptBlock(
      id: block.id,
      content: block.content,
      depth: block.depth,
      role: block.role,
    ),
  ),
);

/// The messages plugins added with `event.addContext` for the request being
/// built, by session. Set from `generation:prepare` just before the prompt
/// inputs are collected and cleared right after, so they reach that one
/// request and nothing else (not a preview, not the next turn).
class PluginPromptContexts {
  final Map<String, List<RuntimePromptBlock>> _bySession = {};

  void set(String sessionId, List<PluginPromptContext> contexts) {
    if (contexts.isEmpty) {
      _bySession.remove(sessionId);
      return;
    }
    _bySession[sessionId] = List.unmodifiable([
      for (var i = 0; i < contexts.length; i++)
        RuntimePromptBlock(
          id: 'plugin:${contexts[i].pluginId}:$i',
          content: contexts[i].text,
          // Depth 0: right after the last message of the history, where
          // Tavo's `afterChatHistory` puts it.
          depth: 0,
          role: contexts[i].role,
        ),
    ]);
  }

  void clear(String sessionId) => _bySession.remove(sessionId);

  List<RuntimePromptBlock> blocksFor(String sessionId) =>
      _bySession[sessionId] ?? const [];
}

final pluginPromptContextsProvider = Provider<PluginPromptContexts>(
  (ref) => PluginPromptContexts(),
);

final promptInputsCollectorProvider = Provider<PromptInputsCollector>((ref) {
  return PromptInputsCollector(
    ref,
    initializeApiConfigs: () async {
      await ref.read(apiListProvider.future);
    },
    readActiveApiConfig: () => ref.read(activeApiConfigProvider),
    injectHistory: ({required sessionId, required messages}) => ref
        .read(extBlocksPromptInjectionProvider)
        .injectIntoHistory(sessionId: sessionId, messages: messages),
    readRuntimePromptBlocks: (sessionId) =>
        _readRuntimePromptBlocks(ref, sessionId),
  );
});

/// Prompt blocks injected at runtime: the ones JavaScript asked for and the
/// ext-block results injected the original extension's way. The latter are
/// computed by the history injection that runs just before this is read.
List<RuntimePromptBlock> _readRuntimePromptBlocks(Ref ref, String sessionId) =>
    List.unmodifiable([
      ...mapRuntimePromptBlocks(
        ref.read(runtimePromptInjectionProvider.notifier).bySession(sessionId),
      ),
      ...ref.read(extBlocksPromptInjectionProvider).promptBlocksFor(sessionId),
      ...ref.read(pluginPromptContextsProvider).blocksFor(sessionId),
    ]);

final promptPayloadBuilderProvider = Provider<PromptPayloadBuilder>((ref) {
  Future<void> initializeApiConfigs() async {
    await ref.read(apiListProvider.future);
  }

  Future<List<ChatMessage>> injectHistory({
    required String sessionId,
    required List<ChatMessage> messages,
  }) => ref
      .read(extBlocksPromptInjectionProvider)
      .injectIntoHistory(sessionId: sessionId, messages: messages);
  List<RuntimePromptBlock> readRuntimePromptBlocks(String sessionId) =>
      _readRuntimePromptBlocks(ref, sessionId);

  return PromptPayloadBuilder(
    ref,
    inputsCollector: ref.watch(promptInputsCollectorProvider),
    initializeApiConfigs: initializeApiConfigs,
    readActiveApiConfig: () => ref.read(activeApiConfigProvider),
    injectHistory: injectHistory,
    readRuntimePromptBlocks: readRuntimePromptBlocks,
    onLorebookVectorSearchDiagnostic: (diagnostic) {
      ref.read(lorebookVectorSearchDiagnosticProvider.notifier).state =
          diagnostic;
    },
  );
});

final lorebookVectorSearchDiagnosticProvider =
    StateProvider<LorebookVectorSearchDiagnostic?>((ref) => null);
