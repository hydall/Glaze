import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/update_check_service.dart';

/// The release notes body release_notes_body.py writes, as the update check
/// reads it back.
const _body = '''<!-- glaze-notes:start -->

<!-- glaze-notes:en -->
## chat

- a **new** badge — thanks to [@x](https://github.com/x)
<!-- /glaze-notes:en -->

<!-- glaze-notes:ru
## чат

- **новый** значок
/glaze-notes:ru -->

Full article: https://hydall.github.io/Glaze/articles/26.12.5/

<!-- glaze-notes:end -->

## Android

- `v26.12.5.apk` — universal
''';

Map<String, dynamic> _release(String body) => {
  'tag_name': 'v26.12.5',
  'html_url': 'https://github.com/hydall/Glaze/releases/tag/v26.12.5',
  'published_at': '2026-12-08T12:00:00Z',
  'body': body,
  'assets': const <Map<String, dynamic>>[],
};

void main() {
  group('release article in the notes', () {
    test('both languages are read, nothing around them', () {
      final article = UpdateCheckService.releaseArticle(_body);
      expect(article.keys, ['en', 'ru']);
      expect(
        article['en'],
        '## chat\n\n- a **new** badge — thanks to [@x](https://github.com/x)',
      );
      expect(article['ru'], '## чат\n\n- **новый** значок');
    });

    test('the update carries it; the flat notes come from the English', () {
      final info = UpdateCheckService.releaseResult(
        _release(_body),
        installedVersion: '26.12.4',
      ).info!;
      expect(info.articleFor('ru'), startsWith('## чат'));
      expect(info.articleFor('de'), startsWith('## chat'));
      expect(info.notes, [
        'a **new** badge — thanks to [@x](https://github.com/x)',
      ]);
    });

    test('a release without the article keeps the old notes', () {
      final info = UpdateCheckService.releaseResult(
        _release('## Changes\n\n• fix one\n\n## Android\n\n- apk'),
        installedVersion: '26.12.4',
      ).info!;
      expect(info.article, isEmpty);
      expect(info.articleFor('en'), isNull);
      expect(info.notes, ['fix one', 'apk']);
    });

    test(
      'matches what release_notes_body.py writes',
      () async {
        final dir = await Directory.systemTemp.createTemp('glaze-notes');
        addTearDown(() => dir.delete(recursive: true));
        File('${dir.path}/en.md').writeAsStringSync('## chat\n\n- english\n');
        File(
          '${dir.path}/ru.md',
        ).writeAsStringSync('## чат\n\n- русский --> стрелка\n');
        File(
          '${dir.path}/body.md',
        ).writeAsStringSync('## Changes\n\n• commit\n\n## Android\n\n- apk\n');
        final run = await Process.run('python3', [
          '.github/scripts/release_notes_body.py',
          '--version',
          '26.12.5',
          '--body',
          '${dir.path}/body.md',
          '--en',
          '${dir.path}/en.md',
          '--ru',
          '${dir.path}/ru.md',
          '--out',
          '${dir.path}/out.md',
        ]);
        expect(run.exitCode, 0, reason: '${run.stderr}');
        final out = File('${dir.path}/out.md').readAsStringSync();
        expect(UpdateCheckService.releaseArticle(out), {
          'en': '## chat\n\n- english',
          'ru': '## чат\n\n- русский --> стрелка',
        });
        // The release page shows English only: Russian is inside a comment,
        // and its own `-->` does not end that comment early.
        expect(out, isNot(contains('<details>')));
        expect(out, isNot(contains('русский -->')));
        expect(out, contains('<!-- glaze-notes:ru\n'));
        expect(out, isNot(contains('• commit')));
        expect(out, contains('## Android'));
      },
      skip: _hasPython() ? false : 'python3 is not installed',
    );
  });
}

bool _hasPython() {
  try {
    return Process.runSync('python3', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}
