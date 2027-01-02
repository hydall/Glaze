import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/background_work_chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport_request.dart';
import 'package:glaze_flutter/core/llm/transport/llm_capture_context.dart';
import 'package:glaze_flutter/core/services/background_work/background_task.dart';
import 'package:glaze_flutter/core/services/background_work/background_work.dart';
import 'package:glaze_flutter/core/services/background_work/background_work_notice.dart';
import 'package:glaze_flutter/core/services/background_work/background_work_surface.dart';

/// Writes down what the platform was asked for. A title, or null for hide.
class _FakeSurface implements BackgroundWorkSurface {
  _FakeSurface({this.isSupported = true});

  @override
  final bool isSupported;

  final List<String?> calls = [];
  bool refuse = false;

  /// When set, `show` does not answer before it completes.
  Completer<void>? gate;

  @override
  Future<bool> show(BackgroundWorkNotice notice) async {
    calls.add(notice.toString());
    await gate?.future;
    return !refuse;
  }

  @override
  Future<void> hide() async => calls.add(null);
}

class _PendingTransport implements ChatTransport {
  final done = Completer<void>();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #stream ? done.future : null;
}

const _ms = Duration(milliseconds: 1);

// `testWidgets` for its clock: the timers below run on `tester.pump`.
void main() {
  late _FakeSurface surface;
  late BackgroundWork work;

  BackgroundWork workOn(BackgroundWorkSurface surface) => BackgroundWork(
    surface,
    translate: (key, {namedArgs}) =>
        key.replaceFirst('background_task_', '') +
        (namedArgs == null ? '' : ' ${namedArgs['count']}'),
  );

  setUp(() {
    surface = _FakeSurface();
    work = workOn(surface);
  });

  testWidgets('a short request with the app open shows nothing', (
    tester,
  ) async {
    final handle = work.begin(BackgroundTask.embedding);
    await tester.pump(_ms * 300);
    handle.end();
    await tester.pump(const Duration(seconds: 5));

    expect(surface.calls, isEmpty);
  });

  testWidgets('work is announced, followed and taken down after it', (
    tester,
  ) async {
    final handle = work.begin(BackgroundTask.reply, detail: 'Aria');
    await tester.pump(_ms * 600);
    expect(surface.calls, ['reply — Aria']);

    final image = work.begin(BackgroundTask.image);
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, startsWith('background_work_title_many 2'));

    handle.end();
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, startsWith('image'));

    image.end();
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, isNull);
    expect(surface.calls, hasLength(4));
  });

  testWidgets('leaving the app announces running work at once', (tester) async {
    final handle = work.begin(BackgroundTask.reply, detail: 'Aria');
    await tester.pump(_ms * 100);
    work.setAppInForeground(false);
    await tester.pump(_ms);

    expect(surface.calls, ['reply — Aria']);
    handle.end();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a gap between two requests keeps the hold in the background', (
    tester,
  ) async {
    work.setAppInForeground(false);
    final first = work.begin(BackgroundTask.studio);
    await tester.pump(_ms);
    first.end();
    await tester.pump(const Duration(seconds: 8));
    final second = work.begin(BackgroundTask.studio);
    await tester.pump(const Duration(seconds: 30));
    expect(surface.calls, hasLength(1));

    second.end();
    await tester.pump(const Duration(seconds: 10));
    expect(surface.calls.last, isNull);
  });

  testWidgets('fast progress rewrites the text once a second', (tester) async {
    final handle = work.begin(BackgroundTask.cloudSync);
    await tester.pump(_ms * 600);
    for (var i = 1; i <= 20; i++) {
      handle.detail = '$i / 20';
      await tester.pump(_ms * 100);
    }
    expect(surface.calls.length, inInclusiveRange(2, 4));

    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, 'cloud_sync — 20 / 20');
    handle.end();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('ending twice does not end somebody else\'s work', (
    tester,
  ) async {
    final first = work.begin(BackgroundTask.image);
    final second = work.begin(BackgroundTask.image);
    await tester.pump(_ms * 600);
    first.end();
    first.end();
    await tester.pump(const Duration(seconds: 5));
    expect(work.running, [BackgroundTask.image]);
    expect(surface.calls, isNot(contains(null)));

    second.end();
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, isNull);
  });

  testWidgets('a refusal waits for the next occasion instead of looping', (
    tester,
  ) async {
    surface.refuse = true;
    work.setAppInForeground(false);
    final handle = work.begin(BackgroundTask.cloudSync);
    for (var i = 1; i <= 20; i++) {
      handle.detail = '$i / 20';
      await tester.pump(const Duration(seconds: 1));
    }
    expect(surface.calls, hasLength(1));

    surface.refuse = false;
    work.setAppInForeground(true);
    await tester.pump(_ms * 600);
    expect(surface.calls, hasLength(2));

    handle.end();
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, isNull);
  });

  testWidgets('a failed rewrite still takes the notification down', (
    tester,
  ) async {
    final handle = work.begin(BackgroundTask.backupImport);
    await tester.pump(_ms * 600);
    surface.refuse = true;
    handle.detail = '1 / 2';
    await tester.pump(const Duration(seconds: 1));
    handle.end();
    await tester.pump(const Duration(seconds: 1));

    expect(surface.calls, [
      'backup_import — background_work_hint',
      'backup_import — 1 / 2',
      null,
    ]);
  });

  testWidgets('work that ends while the service starts is taken down', (
    tester,
  ) async {
    final gate = surface.gate = Completer<void>();
    final handle = work.begin(BackgroundTask.reply);
    await tester.pump(_ms * 600);
    handle.end();
    await tester.pump(const Duration(seconds: 2));
    expect(surface.calls, hasLength(1));

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls.last, isNull);
  });

  testWidgets('coming back to the app puts a killed notification up again', (
    tester,
  ) async {
    final handle = work.begin(BackgroundTask.reply);
    work.setAppInForeground(false);
    await tester.pump(_ms);
    work.setAppInForeground(true);
    await tester.pump(const Duration(seconds: 1));
    expect(surface.calls, hasLength(2));

    handle.end();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a platform that needs no hold is never asked for one', (
    tester,
  ) async {
    surface = _FakeSurface(isSupported: false);
    work = workOn(surface);
    final handle = work.begin(BackgroundTask.reply);
    expect(work.running, [BackgroundTask.reply]);
    handle.end();
    expect(work.running, isEmpty);
    expect(surface.calls, isEmpty);
  });

  test('run ends the work when the body throws', () async {
    work = workOn(_FakeSurface(isSupported: false));
    await expectLater(
      work.run(BackgroundTask.download, () async => throw StateError('no')),
      throwsStateError,
    );
    expect(work.running, isEmpty);
  });

  test('a model request is work from its start to its last chunk', () async {
    work = workOn(_FakeSurface(isSupported: false));
    final inner = _PendingTransport();
    final stream = BackgroundWorkChatTransport(inner, work: work).stream(
      request: const ChatTransportRequest(
        endpoint: '',
        apiKey: '',
        model: '',
        messages: [],
        maxTokens: 1,
        temperature: 1,
        topP: 1,
        captureContext: LlmCaptureContext(stage: 'summary'),
      ),
    );
    expect(work.running, [BackgroundTask.summary]);

    inner.done.complete();
    await stream;
    expect(work.running, isEmpty);
  });
}
