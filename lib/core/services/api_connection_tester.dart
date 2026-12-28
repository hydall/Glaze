import 'package:dio/dio.dart';

import '../llm/embedding_service.dart';
import '../llm/transport/chat_transport.dart';
import '../llm/transport/chat_transport_request.dart';
import '../llm/transport/endpoint_normalizer.dart';
import '../llm/transport/llm_protocol.dart';
import '../llm/transport/same_origin_redirect_interceptor.dart';
import '../llm/transport/transport_factory.dart';
import '../llm/transport/trusted_router_endpoint.dart';
import '../llm/transport/vertex_endpoint.dart';

sealed class ApiTestResult {
  const ApiTestResult();
}

class ApiTestSuccess extends ApiTestResult {
  final String message;
  const ApiTestSuccess(this.message);
}

class ApiTestFailure extends ApiTestResult {
  final Object error;
  const ApiTestFailure(this.error);
}

class ApiConnectionTester {
  final ChatTransport Function(String protocol) _pickTransport;
  final Dio? _dio;

  ApiConnectionTester({
    ChatTransport Function(String protocol)? pickTransport,
    this._dio,
  }) : _pickTransport = pickTransport ?? pickChatTransport;

  Future<ApiTestResult> testLlm({
    required String endpoint,
    required String apiKey,
    required String model,
    String protocol = LlmProtocol.customChatCompletion,
    bool useResponsesApi = false,
  }) async {
    try {
      final effectiveProtocol = _normalizedProtocol(protocol);
      final transport = _pickTransport(effectiveProtocol);
      final requestEndpoint = EndpointNormalizer.persistedLlmEndpoint(
        raw: endpoint,
        protocol: effectiveProtocol,
        model: model,
        stream: false,
        useResponsesApi: useResponsesApi,
      );
      // TrustedRouter lists its models to anyone, so the key is checked first.
      if (TrustedRouterEndpoint.matches(requestEndpoint)) {
        final dio =
            _dio ?? createLlmDio(receiveTimeout: const Duration(seconds: 30));
        await dio.get<dynamic>(
          TrustedRouterEndpoint.keyUrl,
          options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
        );
      }
      // Vertex has no model listing, only a built-in list that would "succeed"
      // without a request — so it is tested with a real one, which needs a
      // model to be addressed to.
      final isVertex =
          effectiveProtocol == LlmProtocol.gemini &&
          VertexEndpoint.matches(requestEndpoint);
      if (isVertex && model.trim().isEmpty) {
        return const ApiTestFailure('Pick a model to test Vertex AI');
      }
      final models = isVertex
          ? const <Map<String, dynamic>>[]
          : await transport.fetchModels(
              endpoint: requestEndpoint,
              apiKey: apiKey,
            );
      if (models.isEmpty) {
        String? responseText;
        await transport.stream(
          request: ChatTransportRequest(
            endpoint: requestEndpoint,
            apiKey: apiKey,
            model: model,
            messages: const [
              {'role': 'user', 'content': 'Hi'},
            ],
            maxTokens: 8,
            temperature: 0.0,
            topP: 1.0,
            topK: 0,
            frequencyPenalty: 0.0,
            presencePenalty: 0.0,
            // This is a reachability probe, not a generation. Send the
            // smallest legal body: any sampling parameter here is one more
            // thing a strict endpoint can reject, which would read as a
            // connection failure.
            omitTemperature: true,
            omitTopP: true,
            omitTopK: true,
            omitFrequencyPenalty: true,
            omitPresencePenalty: true,
            stream: false,
            useResponsesApi: useResponsesApi,
          ),
          onComplete: (text, _, {rawResponseJson}) => responseText = text,
          onError: (e) => throw e,
        );
        if (responseText != null) {
          return const ApiTestSuccess('Connection successful!');
        }
        return const ApiTestFailure('No response from model');
      }
      if (model.isEmpty) {
        return const ApiTestSuccess('Connection successful!');
      }
      final exists = models.any((m) => m['id'] == model);
      return exists
          ? ApiTestSuccess('Connection successful! Model "$model" found.')
          : ApiTestSuccess('Connected, but "$model" not found.');
    } catch (e) {
      return ApiTestFailure(e);
    }
  }

  String _normalizedProtocol(String protocol) {
    return LlmProtocol.isValid(protocol)
        ? protocol
        : LlmProtocol.customChatCompletion;
  }

  Future<ApiTestResult> testEmbedding({
    required String endpoint,
    required String apiKey,
    required String model,
    int maxChunkTokens = 64,
  }) async {
    try {
      final config = EmbeddingConfig(
        endpoint: endpoint,
        apiKey: apiKey,
        model: model,
        maxChunkTokens: maxChunkTokens,
      );
      final result = await EmbeddingService().getEmbeddings(
        ['test'],
        config,
        foreground: true,
      );
      if (result.isNotEmpty && result.first.isNotEmpty) {
        return ApiTestSuccess('Connected (dim: ${result.first.length})');
      }
      return const ApiTestFailure('Empty response from embedding API');
    } catch (e) {
      return ApiTestFailure(e);
    }
  }
}
