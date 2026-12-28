import 'endpoint_normalizer.dart';
import 'llm_protocol.dart';
import 'trusted_router_endpoint.dart';
import 'vertex_endpoint.dart';

/// Who a connection talks to — the main choice on the API screen, stored in
/// `ApiConfig.providerId`.
///
/// A provider is a name for a protocol plus an official address. Requests are
/// still driven by `ApiConfig.protocol` and `ApiConfig.endpoint`; the provider
/// only decides what those two are and which fields the editor shows.
/// [custom] leaves both to the user.
///
/// The ids deliberately avoid the bare `openai` and `custom_chat_completion`
/// that older versions wrote for connections of every kind.
class LlmProvider {
  LlmProvider._();

  static const String aiStudio = 'ai_studio';
  static const String vertex = 'vertex';
  static const String anthropic = 'anthropic';
  static const String chatGpt = 'chatgpt';
  static const String openrouter = 'openrouter';
  static const String trustedRouter = 'trustedrouter';
  static const String deepSeek = 'deepseek';
  static const String custom = 'custom';

  /// Selector order.
  static const List<String> all = [
    aiStudio,
    vertex,
    anthropic,
    chatGpt,
    openrouter,
    trustedRouter,
    deepSeek,
    custom,
  ];

  /// Brand names, the same in every language. [custom] is translated by the UI.
  static const Map<String, String> labels = {
    aiStudio: 'Google AI Studio',
    vertex: 'Google Vertex AI',
    anthropic: 'Anthropic',
    chatGpt: 'ChatGPT (OpenAI)',
    openrouter: 'OpenRouter',
    trustedRouter: 'TrustedRouter',
    deepSeek: 'DeepSeek',
  };

  /// Protocols offered under [custom]. OpenRouter is absent: its address is
  /// fixed, so as a custom protocol it would only duplicate the provider.
  static const List<String> customProtocols = [
    LlmProtocol.openai,
    LlmProtocol.customChatCompletion,
    LlmProtocol.openaiResponses,
    LlmProtocol.anthropic,
    LlmProtocol.gemini,
  ];

  /// The protocol a provider starts on; null for [custom].
  static String? defaultProtocol(String provider) => switch (provider) {
    aiStudio || vertex => LlmProtocol.gemini,
    anthropic => LlmProtocol.anthropic,
    chatGpt => LlmProtocol.openai,
    openrouter => LlmProtocol.openrouter,
    trustedRouter || deepSeek => LlmProtocol.customChatCompletion,
    _ => null,
  };

  /// The official address of a provider; null for [custom].
  static String? defaultEndpoint(String provider) => switch (provider) {
    aiStudio => 'https://generativelanguage.googleapis.com',
    vertex => const VertexEndpoint().modelsBase,
    anthropic => 'https://api.anthropic.com/v1',
    chatGpt => 'https://api.openai.com/v1',
    openrouter => 'https://openrouter.ai/api/v1',
    trustedRouter => TrustedRouterEndpoint.base,
    deepSeek => 'https://api.deepseek.com/v1',
    _ => null,
  };

  /// The provider a stored connection belongs to.
  ///
  /// This is also the migration of connections saved before providers existed:
  /// it only names what the protocol and address already are, so no request
  /// changes. A connection is given to a provider when it speaks that
  /// provider's protocol to its official host; proxies, unusual pairings and
  /// anything the user explicitly keeps under [custom] stay [custom].
  static String resolve({
    required String providerId,
    required String protocol,
    required String endpoint,
    bool useResponsesApi = false,
  }) {
    if (providerId == custom) return custom;
    if (protocol == LlmProtocol.openrouter) return openrouter;
    if (endpoint.trim().isEmpty) return custom;
    if (protocol == LlmProtocol.gemini && VertexEndpoint.matches(endpoint)) {
      return vertex;
    }
    final origin = EndpointNormalizer.parse(endpoint).origin;
    return switch ((protocol, origin)) {
      (LlmProtocol.gemini, 'https://generativelanguage.googleapis.com') =>
        aiStudio,
      (LlmProtocol.anthropic, 'https://api.anthropic.com') => anthropic,
      (
        LlmProtocol.openai || LlmProtocol.openaiResponses,
        'https://api.openai.com',
      ) =>
        chatGpt,
      (LlmProtocol.customChatCompletion, TrustedRouterEndpoint.origin)
          when !useResponsesApi =>
        trustedRouter,
      (LlmProtocol.customChatCompletion, 'https://api.deepseek.com')
          when !useResponsesApi =>
        deepSeek,
      _ => custom,
    };
  }

  /// Whether a key typed for [endpoint] belongs to [provider] as well, i.e.
  /// both are the same service. Keeps a key from being sent to another vendor
  /// when the provider is switched.
  static bool sharesHost(String provider, String endpoint) {
    final target = defaultEndpoint(provider);
    if (target == null || endpoint.trim().isEmpty) return false;
    if (provider == vertex) return VertexEndpoint.matches(endpoint);
    return EndpointNormalizer.parse(endpoint).origin ==
        EndpointNormalizer.parse(target).origin;
  }
}
