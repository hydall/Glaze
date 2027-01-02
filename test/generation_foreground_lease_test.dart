import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/background_work/background_task.dart';
import 'package:glaze_flutter/core/services/background_work/background_work.dart';
import 'package:glaze_flutter/core/services/generation_notification_service.dart';

void main() {
  test('generation leases are independent and release idempotently', () async {
    final service = GenerationNotificationService.instance;
    final first = await service.acquireGenerationLease();
    final second = await service.acquireGenerationLease();

    expect(service.isGenerating, isTrue);

    await first.release();
    await first.release();
    expect(service.isGenerating, isTrue);

    await second.release();
    expect(service.isGenerating, isFalse);
  });

  test('post-generation leases release idempotently', () async {
    final service = GenerationNotificationService.instance;
    final first = await service.acquirePostGenerationLease();
    final second = await service.acquirePostGenerationLease();

    await first.release();
    await first.release();
    await second.release();
  });

  test('both leases keep the app alive under their own task', () async {
    final service = GenerationNotificationService.instance;
    final reply = await service.acquireGenerationLease();
    final after = await service.acquirePostGenerationLease();
    reply.describe('Aria');

    expect(BackgroundWork.instance.running, [
      BackgroundTask.reply,
      BackgroundTask.replyProcessing,
    ]);

    await reply.release();
    await after.release();
    expect(BackgroundWork.instance.running, isEmpty);
  });
}
