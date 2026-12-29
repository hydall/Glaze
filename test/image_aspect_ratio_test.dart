import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/llm_request_capture.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/services/image_aspect_ratio.dart';
import 'package:glaze_flutter/features/image_gen/services/image_gen_dispatcher.dart';

void main() {
  const naistera = ImageGenSettings(
    apiType: ImageGenApiType.naistera,
    naisteraModel: 'gpt-image-2',
    naisteraAspectRatio: '16:9',
  );
  String? sent(ImageGenSettings settings, String? asked) =>
      sentAspectRatio(settings, asked, withReferences: false);

  test('a ratio the service lacks becomes the closest one it has', () {
    expect(sent(naistera, '3:4'), '2:3');
    expect(sent(naistera, '4:5'), '2:3');
    expect(sent(naistera, '4:3'), '3:2');
    expect(sent(naistera, '21:9'), '16:9');
    expect(sent(naistera, '1:2'), '9:16');
  });

  test('a ratio the service takes is kept', () {
    expect(sent(naistera, ' 9:16 '), '9:16');
    expect(
      sent(naistera.copyWith(apiType: ImageGenApiType.routmy), '3:4'),
      '3:4',
    );
  });

  test('without a usable ratio the configured one stays', () {
    for (final asked in [null, '', 'tall', '0:3', '[aspect ratio]']) {
      expect(sent(naistera, asked), '16:9');
    }
  });

  test('a service that takes a size has no ratio', () {
    expect(sent(const ImageGenSettings(), '3:4'), isNull);
  });

  test('the inspector shows the ratio that is sent', () async {
    final sink = _Sink();
    final before = LlmRequestCapture.sink;
    LlmRequestCapture.sink = sink;
    addTearDown(() => LlmRequestCapture.sink = before);

    await expectLater(
      const ImageGenDispatcher().generate(
        settings: naistera,
        prompt: '1girl',
        references: const [],
        llmEndpoint: '',
        llmApiKey: '',
        instructionAspectRatio: '3:4',
        cancelToken: CancelToken()..cancel(),
      ),
      throwsA(isA<DioException>()),
    );
    expect(sink.events.single.request['aspectRatio'], '2:3');
  });
}

class _Sink implements LlmRequestCaptureSink {
  final events = <LlmRequestCaptureEvent>[];

  @override
  void record(LlmRequestCaptureEvent event) => events.add(event);
}
