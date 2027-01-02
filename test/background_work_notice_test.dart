import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/background_work/background_task.dart';
import 'package:glaze_flutter/core/services/background_work/background_work_notice.dart';

String _translate(String key, {Map<String, String>? namedArgs}) =>
    namedArgs == null ? key : '$key(${namedArgs['count']})';

BackgroundWorkNotice? _describe(List<(BackgroundTask, String?)> running) =>
    BackgroundWorkNotice.describe([
      for (final (task, detail) in running) (task: task, detail: detail),
    ], _translate);

void main() {
  group('the text of the notification', () {
    test('there is none when nothing runs', () {
      expect(_describe([]), isNull);
    });

    test('one task is the title, with what it works on below', () {
      expect(
        _describe([(BackgroundTask.reply, 'Aria')]),
        const BackgroundWorkNotice(
          title: 'background_task_reply',
          text: 'Aria',
        ),
      );
      expect(
        _describe([(BackgroundTask.image, null)]),
        const BackgroundWorkNotice(
          title: 'background_task_image',
          text: 'background_work_hint',
        ),
      );
    });

    test('the request inside a reply is not a second task', () {
      expect(
        _describe([
          (BackgroundTask.reply, 'Aria'),
          (BackgroundTask.reply, null),
          (BackgroundTask.textGeneration, null),
          (BackgroundTask.replyProcessing, null),
        ]),
        const BackgroundWorkNotice(
          title: 'background_task_reply',
          text: 'Aria',
        ),
      );
    });

    test('a generic label stands when nothing more precise runs', () {
      expect(
        _describe([(BackgroundTask.replyProcessing, null)])!.title,
        'background_task_reply_processing',
      );
    });

    test('several tasks are counted and listed in a fixed order', () {
      expect(
        _describe([
          (BackgroundTask.cloudSync, '3 / 20'),
          (BackgroundTask.image, null),
          (BackgroundTask.reply, 'Aria'),
          (BackgroundTask.reply, 'Bram'),
        ]),
        const BackgroundWorkNotice(
          title: 'background_work_title_many(3)',
          text:
              'background_task_reply: Aria, Bram · background_task_image · '
              'background_task_cloud_sync: 3 / 20',
        ),
      );
    });
  });

  group('the task of a model request', () {
    for (final (stage, task) in <(String?, BackgroundTask)>[
      (null, BackgroundTask.textGeneration),
      ('something_new', BackgroundTask.textGeneration),
      ('main', BackgroundTask.reply),
      ('studio.final', BackgroundTask.reply),
      ('studio.director', BackgroundTask.studio),
      ('cleaner.rewrite', BackgroundTask.studio),
      ('ledger.turn', BackgroundTask.studio),
      ('extblock.infoblock', BackgroundTask.extBlocks),
      ('card.collector', BackgroundTask.cardRewrite),
      ('card_writer', BackgroundTask.cardRewrite),
      ('lorebook_writer', BackgroundTask.cardRewrite),
      ('summary', BackgroundTask.summary),
      ('memory.draft', BackgroundTask.memory),
      ('translation', BackgroundTask.translation),
      ('image.generate', BackgroundTask.image),
      ('embedding.recall', BackgroundTask.embedding),
    ]) {
      test('$stage is ${task.name}', () {
        expect(BackgroundTask.forLlmStage(stage), task);
      });
    }
  });

  test('every text exists in both languages', () {
    for (final path in [
      'assets/translations/en.json',
      'assets/translations/ru.json',
    ]) {
      final texts = jsonDecode(File(path).readAsStringSync()) as Map;
      for (final key in [
        for (final task in BackgroundTask.values) task.labelKey,
        'background_work_channel',
        'background_work_channel_desc',
        'background_work_hint',
        'background_work_title_many',
      ]) {
        expect(texts[key], isA<String>(), reason: '$key in $path');
      }
      expect(texts['background_work_title_many'], contains('{count}'));
    }
  });
}
