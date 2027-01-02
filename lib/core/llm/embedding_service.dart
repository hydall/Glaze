import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:easy_localization/easy_localization.dart';

import '../services/background_work/background_task.dart';
import '../services/background_work/background_work.dart';
import '../utils/error_format.dart';
import 'transport/llm_capture_context.dart';
import 'transport/llm_request_capture.dart';

import 'embedding_request_gate.dart';
import 'transport/endpoint_normalizer.dart';
import 'transport/endpoint_resolution_cache.dart';
import 'transport/same_origin_redirect_interceptor.dart';

class EmbeddingConfig {
  final String endpoint;
  final String apiKey;
  final String model;
  final int maxChunkTokens;
  final int requestsPerMinute;

  const EmbeddingConfig({
    required this.endpoint,
    this.apiKey = '',
    this.model = '',
    this.maxChunkTokens = 8192,
    this.requestsPerMinute = 50,
  });
}

/// Resolves a raw embedding endpoint into the concrete `/embeddings` URL.
///
/// Shares [EndpointNormalizer] with the chat transports, so the vector
/// endpoint tolerates exactly what the chat endpoint tolerates: a missing
/// scheme (which iOS's HTTP stack rejects outright), a missing or misspelled
/// `/v1`, or a full `…/v1/embeddings` pasted from the provider's docs.
String resolveEmbeddingEndpoint(String endpoint) =>
    EndpointNormalizer.embeddingsUrl(endpoint);

String embeddingModelSignature(EmbeddingConfig config) {
  final endpoint = resolveEmbeddingEndpoint(config.endpoint);
  final model = config.model.trim();
  return '${endpoint.isEmpty ? '<endpoint>' : endpoint}|'
      '${model.isEmpty ? '<model>' : model}|chunks:${config.maxChunkTokens}';
}

Map<String, dynamic> embeddingMetadataForConfig(
  EmbeddingConfig config,
  List<List<double>> vectors, {
  List<String>? hints,
  List<Map<String, dynamic>>? chunks,
  Map<String, dynamic> extra = const {},
}) {
  final metadata = <String, dynamic>{...extra};
  if (hints != null) metadata['hints'] = hints;
  if (chunks != null) metadata['chunks'] = chunks;
  metadata['embeddingModel'] = config.model.trim();
  metadata['embeddingEndpoint'] = resolveEmbeddingEndpoint(config.endpoint);
  metadata['embeddingSignature'] = embeddingModelSignature(config);
  metadata['embeddingDimension'] = vectors.isEmpty ? 0 : vectors.first.length;
  return metadata;
}

class RateLimitException implements Exception {
  final int retryAfter;
  RateLimitException(this.retryAfter);
  @override
  String toString() => 'Rate limited. Retry after ${retryAfter}s';
}

class EmbeddingChunk {
  final String text;
  final List<double> vector;

  const EmbeddingChunk({required this.text, required this.vector});
}

/// Caches embedding results for a short window so repeat calls during
/// a single generation (memory + lorebook + macro lookup often share
/// queries) hit the cache instead of the network. Entries expire after
/// [ttl] and the cache is bounded by [maxEntries] LRU.
class _EmbeddingCache {
  static const Duration ttl = Duration(seconds: 60);
  static const int maxEntries = 100;

  final LinkedHashMap<String, _Entry> _store = LinkedHashMap();

  String _key(String text, EmbeddingConfig config) =>
      '${resolveEmbeddingEndpoint(config.endpoint)}|${config.model}|'
      '${text.hashCode}|$text';

  List<double>? get(String text, EmbeddingConfig config) {
    final entry = _store[_key(text, config)];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.createdAt) > ttl) {
      _store.remove(_key(text, config));
      return null;
    }
    // Refresh recency: move-to-end on hit (LRU semantics).
    _store.remove(_key(text, config));
    _store[_key(text, config)] = entry;
    return entry.vector;
  }

  void put(String text, EmbeddingConfig config, List<double> vector) {
    final key = _key(text, config);
    _store.remove(key);
    _store[key] = _Entry(DateTime.now(), vector);
    while (_store.length > maxEntries) {
      _store.remove(_store.keys.first);
    }
  }
}

class _Entry {
  final DateTime createdAt;
  final List<double> vector;
  _Entry(this.createdAt, this.vector);
}

/// One embedding HTTP call, timed for the session log: how long it queued in
/// [EmbeddingRequestRateLimiter], how long the request itself took, and how
/// long this service's HTTP client had been idle before it (a connection left over from
/// before a long idle stretch is the suspect when a request hangs).
///
/// Foreground calls — a generation is waiting on them — are always logged;
/// background indexing only when slow or failed, so a long chat's indexing
/// does not flood the log.
class _EmbeddingRequestTiming {
  _EmbeddingRequestTiming({
    required this.stage,
    required this.foreground,
    required this.inputs,
    required DateTime? lastFinishedAt,
  }) : _idleMs = lastFinishedAt == null
           ? null
           : DateTime.now().difference(lastFinishedAt).inMilliseconds;

  static const int _slowBackgroundMs = 2000;

  final String stage;
  final bool foreground;
  final int inputs;
  final int? _idleMs;
  final Stopwatch _watch = Stopwatch()..start();
  int? _queueMs;

  /// `ok`, an HTTP status, a Dio error type, or the default when the call
  /// never got as far as the network (cancelled while queued).
  String outcome = 'not sent';

  void sent() => _queueMs = _watch.elapsedMilliseconds;

  bool get wasSent => _queueMs != null;

  void finish() {
    final totalMs = _watch.elapsedMilliseconds;
    final queueMs = _queueMs ?? totalMs;
    final httpMs = _queueMs == null ? null : totalMs - _queueMs!;
    if (!foreground && outcome == 'ok' && totalMs < _slowBackgroundMs) return;
    debugPrint(
      '[embedding] stage=$stage ${foreground ? 'foreground' : 'background'} '
      'inputs=$inputs queueMs=$queueMs httpMs=${httpMs ?? '-'} '
      'idleBeforeMs=${_idleMs ?? '-'} outcome=$outcome',
    );
  }
}

class EmbeddingService {
  static const String _embeddingsRoute = '/embeddings';

  final Dio _dio = createLlmDio(receiveTimeout: const Duration(seconds: 60));
  final _EmbeddingCache _cache = _EmbeddingCache();

  /// When this service's last HTTP call ended. Each service has its own
  /// [Dio] and so its own connection pool; the idle gap is per pool.
  DateTime? _lastRequestFinishedAt;

  /// [foreground] marks a request someone is waiting on right now (a query
  /// embedding for the current generation); it is let through before any
  /// queued background indexing. See [EmbeddingRequestRateLimiter].
  Future<List<List<double>>> getEmbeddings(
    List<String> texts,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) async {
    final allChunks = <List<String>>[];
    final chunkMap = <int, int>{};

    int chunkOffset = 0;
    for (int i = 0; i < texts.length; i++) {
      final chunks = _chunkText(texts[i], config.maxChunkTokens);
      allChunks.add(chunks);
      for (int j = 0; j < chunks.length; j++) {
        chunkMap[chunkOffset + j] = i;
      }
      chunkOffset += chunks.length;
    }

    final flatChunks = allChunks.expand((c) => c).toList();
    final allVectors = await _batchEmbed(
      flatChunks,
      config,
      cancelToken: cancelToken,
      captureContext: captureContext,
      foreground: foreground,
    );

    final result = <List<double>>[];
    int offset = 0;
    for (final chunks in allChunks) {
      if (chunks.length == 1) {
        result.add(allVectors[offset]);
      } else {
        result.add(
          _averageVectors(allVectors.sublist(offset, offset + chunks.length)),
        );
      }
      offset += chunks.length;
    }

    return result;
  }

  /// [foreground]: see [getEmbeddings].
  Future<List<EmbeddingChunk>> getEmbeddingsWithChunks(
    List<String> texts,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) async {
    final allChunks = <String>[];
    final textChunkRanges = <_ChunkRange>[];

    for (final text in texts) {
      final chunks = _chunkText(text, config.maxChunkTokens);
      final start = allChunks.length;
      allChunks.addAll(chunks);
      textChunkRanges.add(_ChunkRange(start: start, end: allChunks.length));
    }

    final allVectors = await _batchEmbed(
      allChunks,
      config,
      cancelToken: cancelToken,
      captureContext: captureContext,
      foreground: foreground,
    );

    final result = <EmbeddingChunk>[];
    int offset = 0;
    for (int i = 0; i < texts.length; i++) {
      final range = textChunkRanges[i];
      final chunks = allChunks.sublist(range.start, range.end);
      final vectors = allVectors.sublist(
        range.start - offset + offset,
        range.end - offset + offset,
      );

      for (int j = 0; j < chunks.length; j++) {
        result.add(EmbeddingChunk(text: chunks[j], vector: vectors[j]));
      }
      offset = range.end;
    }

    return result;
  }

  Future<List<List<double>>> _batchEmbed(
    List<String> chunks,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) => BackgroundWork.instance.run(
    BackgroundTask.embedding,
    () => _embedInBatches(
      chunks,
      config,
      cancelToken: cancelToken,
      captureContext: captureContext,
      foreground: foreground,
    ),
  );

  Future<List<List<double>>> _embedInBatches(
    List<String> chunks,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) async {
    const batchSize = 32;
    final allVectors = <List<double>>[];

    for (int i = 0; i < chunks.length; i += batchSize) {
      final batch = chunks.sublist(i, (i + batchSize).clamp(0, chunks.length));

      // Split the batch into cache hits and misses so we only spend HTTP
      // budget on the misses, and slot the returned vectors back in the
      // same positions for the caller.
      final cached = <int, List<double>>{};
      final missingIndices = <int>[];
      for (int j = 0; j < batch.length; j++) {
        final hit = _cache.get(batch[j], config);
        if (hit != null) {
          cached[j] = hit;
        } else {
          missingIndices.add(j);
        }
      }

      if (missingIndices.isEmpty) {
        for (int j = 0; j < batch.length; j++) {
          allVectors.add(cached[j]!);
        }
        continue;
      }

      final missingTexts = [for (final idx in missingIndices) batch[idx]];
      final vectors = await _callEmbeddingApi(
        missingTexts,
        config,
        cancelToken: cancelToken,
        captureContext: captureContext,
        foreground: foreground,
      );
      final batchVectors = List<List<double>?>.filled(batch.length, null);
      for (final entry in cached.entries) {
        batchVectors[entry.key] = entry.value;
      }
      for (int k = 0; k < missingIndices.length; k++) {
        final originalIdx = missingIndices[k];
        final vector = vectors[k];
        _cache.put(batch[originalIdx], config, vector);
        batchVectors[originalIdx] = vector;
      }
      for (final vector in batchVectors) {
        if (vector != null) allVectors.add(vector);
      }

      if (i + batchSize < chunks.length) {
        if (cancelToken?.isCancelled == true) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    return allVectors;
  }

  Future<List<List<double>>> _callEmbeddingApi(
    List<String> texts,
    EmbeddingConfig config, {
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
    bool foreground = false,
  }) async {
    if (texts.isEmpty) return [];

    final urls = EndpointResolutionCache.order(
      config.endpoint,
      _embeddingsRoute,
      EndpointNormalizer.embeddingsCandidates(config.endpoint),
    );
    if (urls.isEmpty) {
      throw 'Embedding endpoint is empty or not a valid URL';
    }
    // Both would only come back as a bare 400/404 from the provider. Anthropic
    // is reachable through "use LLM API", but serves no embeddings at all.
    if (Uri.tryParse(urls.first)?.host.toLowerCase() == 'api.anthropic.com') {
      throw 'error_embedding_anthropic_unsupported'.tr();
    }
    if (config.model.trim().isEmpty) {
      throw 'error_embedding_model_missing'.tr();
    }

    final headers = <String, String>{'Content-Type': 'application/json'};
    if (config.apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${config.apiKey}';
    }

    final requestToken = EmbeddingRequestGate.beginRequest(cancelToken);
    final timing = _EmbeddingRequestTiming(
      stage: captureContext?.stage ?? 'embedding',
      foreground: foreground,
      inputs: texts.length,
      lastFinishedAt: _lastRequestFinishedAt,
    );
    try {
      if (requestToken.isCancelled) {
        throw requestToken.cancelError!;
      }
      await EmbeddingRequestRateLimiter.acquire(
        config.requestsPerMinute,
        requestToken,
        foreground: foreground,
      );
      timing.sent();
      // Embeddings never touch a chat transport, so nothing captured them and
      // a turn's vector search was invisible in the Requests timeline. Only the
      // texts that actually go out are recorded — cache hits never reach here.
      LlmRequestCapture.recordAuxiliary(
        stage: captureContext?.stage ?? 'embedding',
        endpoint: config.endpoint,
        model: config.model,
        context: captureContext,
        messages: [
          for (final text in texts) {'role': 'input', 'content': text},
        ],
        params: {'inputCount': texts.length},
      );
      final response = await _postEmbeddings(
        urls: urls,
        rawEndpoint: config.endpoint,
        body: {'model': config.model, 'input': texts},
        headers: headers,
        requestToken: requestToken,
      );
      timing.outcome = 'ok';

      final data = response.data;
      if (data == null) throw 'Empty response';

      if (data['error'] != null) {
        final msg = data['error']['message'] ?? data['error'].toString();
        throw 'API error: $msg';
      }

      final dataList = data['data'] as List<dynamic>?;
      if (dataList == null) {
        throw 'Invalid embedding response: missing data array';
      }

      dataList.sort(
        (a, b) => ((a as Map)['index'] as int? ?? 0).compareTo(
          (b as Map)['index'] as int? ?? 0,
        ),
      );

      return dataList.map((item) {
        final embedding = (item as Map)['embedding'] as List<dynamic>;
        return embedding.map((v) => (v as num).toDouble()).toList();
      }).toList();
    } on DioException catch (e) {
      timing.outcome = e.response?.statusCode != null
          ? 'http ${e.response!.statusCode}'
          : 'dio:${e.type.name}';
      if (e.response?.statusCode == 429) {
        final retryAfter =
            int.tryParse(e.response?.headers.value('retry-after') ?? '') ?? 60;
        throw RateLimitException(retryAfter);
      }
      // Dio's own message is a generic status-code essay; the provider's body
      // is what says which field it rejected (unknown model, bad input, …).
      throw formatError(e);
    } catch (e) {
      if (timing.outcome == 'ok') timing.outcome = 'bad response';
      rethrow;
    } finally {
      EmbeddingRequestGate.endRequest(requestToken);
      timing.finish();
      // Only a call that reached the network used the pool.
      if (timing.wasSent) _lastRequestFinishedAt = DateTime.now();
    }
  }

  /// POSTs to the first candidate URL that answers. A 404/405 means the base
  /// path is wrong rather than the request, so the next candidate is tried
  /// (see [EndpointNormalizer.candidates]); the winner is remembered.
  Future<Response<Map<String, dynamic>>> _postEmbeddings({
    required List<String> urls,
    required String rawEndpoint,
    required Map<String, dynamic> body,
    required Map<String, String> headers,
    required CancelToken requestToken,
  }) async {
    DioException? firstError;
    for (var i = 0; i < urls.length; i++) {
      try {
        final response = await _dio.post<Map<String, dynamic>>(
          urls[i],
          data: body,
          options: Options(headers: headers),
          cancelToken: requestToken,
        );
        EndpointResolutionCache.record(rawEndpoint, _embeddingsRoute, urls[i]);
        return response;
      } on DioException catch (e) {
        final reportable = firstError ?? e;
        firstError = reportable;
        final status = e.response?.statusCode;
        if (i < urls.length - 1 &&
            (status == 404 || status == 405) &&
            !requestToken.isCancelled) {
          continue;
        }
        throw reportable;
      }
    }
    throw firstError!;
  }

  List<String> _chunkText(String text, int maxTokens) {
    if (maxTokens <= 0 || text.isEmpty) return [text];

    final estChars = maxTokens * 4;
    if (text.length <= estChars) return [text];

    final chunks = <String>[];
    var remaining = text;

    while (remaining.isNotEmpty) {
      if (remaining.length <= estChars) {
        chunks.add(remaining);
        break;
      }

      int cutPos = remaining.lastIndexOf('\n', estChars);
      if (cutPos <= 0) {
        cutPos = remaining.lastIndexOf('. ', estChars);
      }
      if (cutPos <= 0) {
        cutPos = remaining.lastIndexOf(' ', estChars);
      }
      if (cutPos <= 0) {
        cutPos = estChars;
      }

      chunks.add(remaining.substring(0, cutPos + 1).trim());
      remaining = remaining.substring(cutPos + 1);
    }

    return chunks.where((c) => c.isNotEmpty).toList();
  }

  List<double> _averageVectors(List<List<double>> vectors) {
    if (vectors.isEmpty) return [];
    if (vectors.length == 1) return vectors.first;

    final dim = vectors.first.length;
    final result = List<double>.filled(dim, 0);

    for (final v in vectors) {
      for (int i = 0; i < dim && i < v.length; i++) {
        result[i] += v[i];
      }
    }

    for (int i = 0; i < dim; i++) {
      result[i] /= vectors.length;
    }

    return result;
  }
}

class _ChunkRange {
  final int start;
  final int end;
  const _ChunkRange({required this.start, required this.end});
}
