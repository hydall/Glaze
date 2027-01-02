import 'package:flutter/foundation.dart';

import 'background_task.dart';

/// Looks a translation key up; `easy_localization`'s `tr` in the app.
typedef NoticeTranslate =
    String Function(String key, {Map<String, String>? namedArgs});

/// The text of the ongoing notification.
@immutable
class BackgroundWorkNotice {
  const BackgroundWorkNotice({required this.title, required this.text});

  /// One notification stands for everything in [running]: a single task is
  /// the title itself, several are counted in the title and listed below.
  /// Null when nothing runs.
  ///
  /// Nested holds are normal — a reply and the model request inside it — so
  /// the tasks are merged by kind, never counted one by one.
  static BackgroundWorkNotice? describe(
    Iterable<({BackgroundTask task, String? detail})> running,
    NoticeTranslate translate,
  ) {
    final details = <BackgroundTask, Set<String>>{};
    for (final (:task, :detail) in running) {
      final known = details.putIfAbsent(task, () => {});
      if (detail != null && detail.isNotEmpty) known.add(detail);
    }
    if (details.isEmpty) return null;
    if (details.keys.any((task) => !task.isGeneric)) {
      details.removeWhere((task, _) => task.isGeneric);
    }

    final tasks = details.keys.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    if (tasks.length == 1) {
      final detail = details[tasks.single]!.join(', ');
      return BackgroundWorkNotice(
        title: translate(tasks.single.labelKey),
        text: detail.isEmpty ? translate('background_work_hint') : detail,
      );
    }
    return BackgroundWorkNotice(
      title: translate(
        'background_work_title_many',
        namedArgs: {'count': '${tasks.length}'},
      ),
      text: [
        for (final task in tasks)
          if (details[task]!.isEmpty)
            translate(task.labelKey)
          else
            '${translate(task.labelKey)}: ${details[task]!.join(', ')}',
      ].join(' · '),
    );
  }

  final String title;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is BackgroundWorkNotice &&
      other.title == title &&
      other.text == text;

  @override
  int get hashCode => Object.hash(title, text);

  @override
  String toString() => '$title — $text';
}
