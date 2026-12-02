import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/llm_call_event.dart';
import 'package:glaze_flutter/core/llm/transport/llm_capture_context.dart';
import 'package:glaze_flutter/core/llm/transport/llm_request_capture.dart';
import 'package:glaze_flutter/core/services/image_storage_service.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_service.dart';

class _RequestSink implements LlmRequestCaptureSink {
  final events = <LlmRequestCaptureEvent>[];

  @override
  void record(LlmRequestCaptureEvent event) => events.add(event);
}

class _CallEventSink implements LlmCallEventSink {
  final events = <LlmCallEvent>[];

  @override
  void recordCallEvent(LlmCallEvent event) => events.add(event);
}

void main() {
  late HttpServer server;
  late _RequestSink requests;
  late _CallEventSink outcomes;

  const rejection = {
    'detail': [
      {
        'loc': ['body', 'prompt'],
        'msg': 'String should have at most 2000 characters',
        'type': 'string_too_long',
      },
    ],
  };

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response
        ..statusCode = 422
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(rejection));
      await request.response.close();
    });
    requests = _RequestSink();
    outcomes = _CallEventSink();
    LlmRequestCapture.sink = requests;
    LlmCallEventCapture.sink = outcomes;
  });

  tearDown(() async {
    LlmRequestCapture.sink = null;
    LlmCallEventCapture.sink = null;
    await server.close(force: true);
  });

  test('a rejected chat image request reaches the chat inspector with the '
      'provider response', () async {
    final service = ImageGenService(ImageStorageService('/tmp/fake_test'));
    final result = await service.processMessageImages(
      text: '[IMG:GEN:{"prompt":"a cat"}]',
      settings: ImageGenSettings(
        enabled: true,
        apiType: ImageGenApiType.openai,
        useSameEndpoint: false,
        customEndpoint: 'http://127.0.0.1:${server.port}/v1',
        customApiKey: 'test-key',
      ),
      llmEndpoint: '',
      llmApiKey: '',
      llmModel: '',
      captureContext: const LlmCaptureContext(
        stage: 'image.generate',
        sessionId: 'session-1',
        messageId: 'message-1',
      ),
    );
    await pumpEventQueue();

    expect(result, contains('[IMG:ERROR:'));

    final request = requests.events.single.context!;
    expect(request.sessionId, 'session-1');
    expect(request.messageId, 'message-1');
    expect(request.callId, isNotNull);
    expect(request.attempt, 1);

    final outcome = outcomes.events.single;
    expect(outcome.kind, 'transport_failed');
    expect(outcome.statusCode, 422);
    expect(outcome.context.sessionId, 'session-1');
    expect(outcome.context.callId, request.callId);
    expect(outcome.context.pipelineRunId, request.pipelineRunId);
    expect(outcome.responseText, contains('string_too_long'));
  });

  test('each picture of one message gets its own call', () async {
    final service = ImageGenService(ImageStorageService('/tmp/fake_test'));
    await service.processMessageImages(
      text: '[IMG:GEN:{"prompt":"one"}] [IMG:GEN:{"prompt":"two"}]',
      settings: ImageGenSettings(
        enabled: true,
        apiType: ImageGenApiType.openai,
        useSameEndpoint: false,
        customEndpoint: 'http://127.0.0.1:${server.port}/v1',
        customApiKey: 'test-key',
      ),
      llmEndpoint: '',
      llmApiKey: '',
      llmModel: '',
      captureContext: const LlmCaptureContext(
        stage: 'image.generate',
        sessionId: 'session-1',
      ),
    );
    await pumpEventQueue();

    final callIds = requests.events.map((e) => e.context!.callId).toSet();
    expect(callIds, hasLength(2));
    expect(
      outcomes.events.map((e) => e.context.callId).toSet(),
      equals(callIds),
    );
  });
}
