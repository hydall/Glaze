import 'endpoint_normalizer.dart';

/// What sets TrustedRouter apart from other Chat Completions hosts: its model
/// list is public, so reading it needs no key and says nothing about one.
class TrustedRouterEndpoint {
  TrustedRouterEndpoint._();

  static const String origin = 'https://api.trustedrouter.com';
  static const String base = '$origin/v1';

  /// Answers 401 to a key that does not work.
  static const String keyUrl = '$base/key';

  /// Asks the model list for a smaller answer.
  static const Map<String, String> modelsQuery = {'view': 'compact'};

  static bool matches(String url) =>
      EndpointNormalizer.parse(url).origin == origin;

  /// Whether a chat or an embedding connection can use [model]. The list also
  /// holds models for images, video and speech; one that does not say what it
  /// returns is kept.
  static bool isTextOrEmbedding(Map<String, dynamic> model) {
    final architecture = model['architecture'];
    final output = architecture is Map
        ? architecture['output_modalities']
        : null;
    return output is! List ||
        output.contains('text') ||
        output.contains('embeddings');
  }
}
