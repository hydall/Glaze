import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../services/background_work/background_task.dart';
import '../../services/background_work/background_work.dart';
import 'chat_transport.dart';
import 'chat_transport_request.dart';

/// [ChatTransport] decorator that keeps the app alive for the length of every
/// model request (see [BackgroundWork]).
///
/// Wraps every transport returned by `pickChatTransport`, so no caller has to
/// remember to. What the request is for comes from the `stage` of its capture
/// context.
class BackgroundWorkChatTransport implements ChatTransport {
  BackgroundWorkChatTransport(this._inner, {BackgroundWork? work})
    : _work = work ?? BackgroundWork.instance;

  final ChatTransport _inner;
  final BackgroundWork _work;

  /// The wrapped transport. Exposed so tests can assert factory routing.
  @visibleForTesting
  ChatTransport get inner => _inner;

  @override
  Future<void> stream({
    required ChatTransportRequest request,
    CancelToken? cancelToken,
    ChatTransportOnUpdate? onUpdate,
    ChatTransportOnComplete? onComplete,
    ChatTransportOnError? onError,
  }) => _work.run(
    BackgroundTask.forLlmStage(request.captureContext?.stage),
    () => _inner.stream(
      request: request,
      cancelToken: cancelToken,
      onUpdate: onUpdate,
      onComplete: onComplete,
      onError: onError,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    required String endpoint,
    required String apiKey,
  }) => _inner.fetchModels(endpoint: endpoint, apiKey: apiKey);
}
