import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/regex_service.dart';
import 'package:glaze_flutter/core/models/character.dart';
import 'package:glaze_flutter/core/models/persona.dart';
import 'package:glaze_flutter/core/models/preset.dart';

void main() {
  test('Memory Book retrieval flag defaults false and round-trips aliases', () {
    final legacy = PresetRegex.fromJson({
      'id': 'legacy',
      'scriptName': 'Legacy',
      'findRegex': '/x/g',
    });
    final optedIn = PresetRegex.fromJson({
      'id': 'opted-in',
      'scriptName': 'Opted in',
      'findRegex': '/x/g',
      'memory_book_retrieval': 1,
    });

    expect(legacy.memoryBookRetrieval, isFalse);
    expect(optedIn.memoryBookRetrieval, isTrue);
    expect(PresetRegex.fromJson(optedIn.toJson()).memoryBookRetrieval, isTrue);
  });

  group('RegexService — ST compatibility (backrefs, flags, substituteRegex)', () {
    RegexApplyContext ctx() => const RegexApplyContext();

    test('Hide html: paired + self-closing tags removed (backrefs + dotAll)', () {
      final script = PresetRegex.fromJson({
        'id': 'hide-html-1',
        'scriptName': 'Hide html',
        'findRegex':
            r'/<([a-zA-Z0-9]+)(?:[^>]*)?>[\s\S]*?<\/\1>|<[a-zA-Z0-9]+(?:[^>]*)?\s*\/?>/g',
        'replaceString': '',
        'placement': [1, 2, 5],
        'isEnabled': true,
      });

      const input =
          'See <div class="x">hello <b>world</b></div> and <br/> and <img src="a.png">';
      final out = applyRegexes(input, 2, 2, [script], ctx());

      expect(out, equals('See  and  and '));
    });

    test('Braille blank jb: space -> U+2800 (braille blank)', () {
      final script = PresetRegex.fromJson({
        'id': 'braille-blank',
        'scriptName': '[RM] ┌ braille blank jb',
        'findRegex': r'/ /g',
        'replaceString': '\u2800',
        'placement': [1, 2, 5],
        'isEnabled': true,
      });

      const input = 'hello world';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('hello\u2800world'));
    });

    test('Reverse braille: U+2800 -> space', () {
      final script = PresetRegex.fromJson({
        'id': 'braille-reverse',
        'scriptName': 'Reverse braille',
        'findRegex': r'/\u2800/g',
        'replaceString': ' ',
        'placement': [1, 2, 5],
        'isEnabled': true,
      });

      const input = 'hello\u2800world';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('hello world'));
    });

    test(
      'ReplaceSpace with substituteRegex:1 — U+3164 (hangul filler) -> space',
      () {
        final script = PresetRegex.fromJson({
          'id': 'replace-space',
          'scriptName': 'ReplaceSpace',
          'findRegex': r'/ㅤ/g',
          'replaceString': ' ',
          'substituteRegex': 1,
          'placement': [1, 2, 5],
          'isEnabled': true,
        });

        const input = 'helloㅤworld';
        final out = applyRegexes(input, 2, 2, [script], ctx());
        expect(out, equals('hello world'));
      },
    );

    test('markdownOnly applies only when isMarkdown is true', () {
      final script = PresetRegex.fromJson({
        'id': 'md-only',
        'name': 'MD only',
        'regex': r'/X/g',
        'replacement': 'Y',
        'markdownOnly': true,
        'placement': [1, 2],
      });

      const input = 'aXb';
      final prompt = applyRegexes(input, 1, 2, [script], ctx(), isPrompt: true);
      expect(prompt, equals('aXb'));

      final md = applyRegexes(input, 1, 2, [script], ctx(), isMarkdown: true);
      expect(md, equals('aYb'));
    });

    test('promptOnly applies only when isPrompt is true', () {
      final script = PresetRegex.fromJson({
        'id': 'prompt-only',
        'name': 'Prompt only',
        'regex': r'/X/g',
        'replacement': 'Y',
        'promptOnly': true,
        'placement': [1, 2],
      });

      const input = 'aXb';
      final hist = applyRegexes(input, 2, 2, [script], ctx());
      expect(hist, equals('aXb'));

      final prompt = applyRegexes(input, 2, 2, [script], ctx(), isPrompt: true);
      expect(prompt, equals('aYb'));
    });

    test(
      'promptOnly keeps its placement: AI-output saver skips preset blocks',
      () {
        // Sola's "Saver" scripts: prompt-only, AI output, from depth 5. They
        // drop old trackers from past replies, never the format template in
        // the preset block that asks for the tracker.
        final saver = PresetRegex.fromJson({
          'id': 'saver',
          'name': 'Saver: Bond Radar',
          'regex': r'/<bond[\s\S]*?<\/bond>/gi',
          'replacement': '',
          'promptOnly': true,
          'placement': [2],
          'minDepth': 5,
        });
        const template = 'Append:\n<bond>\nPair: [NPC]\n</bond>';

        expect(
          applyRegexes(template, 4, 2, [saver], ctx(), isPrompt: true),
          equals(template),
        );
        expect(
          applyRegexes(
            '<bond>x</bond>',
            1,
            2,
            [saver],
            const RegexApplyContext(depth: 6),
            isPrompt: true,
          ),
          equals('<bond>x</bond>'),
        );
        expect(
          applyRegexes(
            'hi<bond>x</bond>',
            2,
            2,
            [saver],
            const RegexApplyContext(depth: 6),
            isPrompt: true,
          ),
          equals('hi'),
        );
      },
    );

    test(
      'markdownOnly + promptOnly runs in both passes, never on stored text',
      () {
        // The pair a user imports to swap spaces for U+2007 on the way out and
        // back on the way in: the "return" half ticks both "Only Format
        // Display" and "Only Format Prompt". ST ORs the two flags, so it must
        // fire in the display pass and in the prompt pass alike.
        final script = PresetRegex.fromJson({
          'id': 'both-only',
          'name': 'Return Normal Spaces',
          'regex': '/\u2007/g',
          'replacement': ' ',
          'markdownOnly': true,
          'promptOnly': true,
          'placement': [1, 2],
          'ephemerality': [1, 2],
        });

        const input = 'a\u2007b';

        expect(
          applyRegexes(input, 2, 2, [script], ctx(), isPrompt: true),
          equals('a b'),
        );
        expect(
          applyRegexes(input, 2, 1, [script], ctx(), isMarkdown: true),
          equals('a b'),
        );
        // Storage pass (run-on-edit): neither flag is set, so the rewrite must
        // not be baked into the message.
        expect(applyRegexes(input, 2, 1, [script], ctx()), equals(input));
      },
    );

    test(
      'promptOnly script rewrites spaces to figure spaces in the prompt',
      () {
        final script = PresetRegex.fromJson({
          'id': 'figure-spaces',
          'name': 'Use Figure Spaces',
          'regex': '/ /g',
          'replacement': '\u2007',
          'promptOnly': true,
          'placement': [1, 2],
          'ephemerality': [1, 2],
        });

        expect(
          applyRegexes('a b', 2, 2, [script], ctx(), isPrompt: true),
          equals('a\u2007b'),
        );
        expect(
          applyRegexes('a b', 2, 1, [script], ctx(), isMarkdown: true),
          equals('a b'),
        );
      },
    );

    test('World Info placement 5 applies to lorebook blocks', () {
      final script = PresetRegex.fromJson({
        'id': 'wi-only',
        'name': 'WI',
        'regex': r'/foo/g',
        'replacement': 'bar',
        'placement': [5],
      });

      const input = 'foo';
      expect(
        applyRegexes(input, 4, 2, [script], ctx(), isPrompt: true),
        equals('foo'),
      );
      expect(
        applyRegexes(input, 5, 2, [script], ctx(), isPrompt: true),
        equals('bar'),
      );
    });

    test('{{match}} in replacement', () {
      final script = PresetRegex.fromJson({
        'id': 'match-ref',
        'name': 'wrap',
        'regex': r'/(\w+)/g',
        'replacement': '[{{match}}]',
        'placement': [2],
      });

      const input = 'hi';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('[hi]'));
    });

    test('legacy placement 4 migrates to ST World Info (5)', () {
      final script = PresetRegex.fromJson({
        'id': 'legacy-wi',
        'name': 'legacy',
        'regex': r'/x/g',
        'replacement': 'Z',
        'placement': [4],
      });

      expect(script.placement, contains(5));
      const input = 'x';
      expect(
        applyRegexes(input, 5, 2, [script], ctx(), isPrompt: true),
        equals('Z'),
      );
    });

    test('HEADER-style: multiline capture groups are resolved', () {
      // Simplified version of the real HEADER regex script
      final script = PresetRegex.fromJson({
        'id': 'header-test',
        'name': 'HEADER',
        'regex':
            r'/\[HEADER\]\s*name:\s*([^\n]+?)\s*status:\s*([^\n]+?)\s*\[\/HEADER\]/g',
        'replacement': r'<div>Name=$1 Status=$2</div>',
        'placement': [2],
      });

      const input =
          '[HEADER]\nname: Элай Марш\nstatus: idle\n[/HEADER]\nSome text.';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('<div>Name=Элай Марш Status=idle</div>\nSome text.'));
    });

    test('BOOTS-style: single capture group resolved for script content', () {
      final script = PresetRegex.fromJson({
        'id': 'boots-test',
        'name': 'BOOTS',
        'regex': r'/\[BOOTS\]([\s\S]*?)\[\/BOOTS\]/g',
        'replacement': r'<div class="boots">$1</div>',
        'placement': [2],
      });

      const input =
          '[BOOTS]\ntitle: My Title\nreflection: deep thoughts\n[/BOOTS]';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(
        out,
        equals(
          '<div class="boots">\ntitle: My Title\nreflection: deep thoughts\n</div>',
        ),
      );
    });

    test('backrefs work even with substituteRegex != 0', () {
      final script = PresetRegex.fromJson({
        'id': 'sub-backref',
        'name': 'sub-backref',
        'regex': r'/(hello) (world)/g',
        'replacement': r'$2 $1',
        'substituteRegex': 1,
        'placement': [2],
      });

      const input = 'hello world';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('world hello'));
    });

    test('no replacement without backrefs still works', () {
      final script = PresetRegex.fromJson({
        'id': 'plain',
        'name': 'plain',
        'regex': r'/foo/g',
        'replacement': 'bar',
        'placement': [2],
      });

      const input = 'foo baz foo';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      expect(out, equals('bar baz bar'));
    });

    test('double-digit capture groups 10+ are resolved correctly', () {
      // Ensure $10 is not eaten as $1 + "0"
      final script = PresetRegex.fromJson({
        'id': 'double-digit',
        'name': 'double-digit',
        'regex': r'/(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)(k)/g',
        'replacement': r'$10-$11',
        'placement': [2],
      });

      const input = 'abcdefghijk';
      final out = applyRegexes(input, 2, 2, [script], ctx());
      // $10 = 'j', $11 = 'k'
      expect(out, equals('j-k'));
    });
  });

  group('RegexService — macros in the replacement (ST parity)', () {
    // ST's runRegexScript ends with `return substituteParams(replaceWithGroups)`
    // on every match, regardless of `substituteRegex` — that flag governs the
    // *find* field only. These tests pin that behavior.
    RegexApplyContext charCtx({
      Map<String, String> sessionVars = const {},
      Map<String, String> globalVars = const {},
    }) => RegexApplyContext(
      char: Character(id: 'char_1', name: 'Alise', createdAt: 0, updatedAt: 0),
      persona: Persona(id: 'persona_1', name: 'Иван'),
      sessionVars: sessionVars,
      globalVars: globalVars,
    );

    PresetRegex cardScript() => PresetRegex.fromJson({
      'id': 'status-card',
      'name': 'status card',
      'regex': r'/\{TRK\|(.*?)\}/g',
      'replacement':
          '<div><b>{{user}}</b>: \$1</div><div><b>{{char}}</b>: \$1</div>',
      'placement': [2],
    });

    test(
      '{{user}} / {{char}} in the replacement expand without macroRules',
      () {
        final out = applyRegexes(
          '{TRK|jacket}',
          2,
          1,
          [cardScript()],
          charCtx(),
          isMarkdown: true,
        );

        expect(
          out,
          equals(
            '<div><b>Иван</b>: jacket</div><div><b>Alise</b>: jacket</div>',
          ),
        );
      },
    );

    test(
      'macros stay literal when no character/macro context is available',
      () {
        final out = applyRegexes(
          '{TRK|jacket}',
          2,
          1,
          [cardScript()],
          const RegexApplyContext(),
          isMarkdown: true,
        );

        expect(out, contains('{{user}}'));
        expect(out, contains('{{char}}'));
      },
    );

    test('macros are substituted after capture groups, like ST', () {
      // A macro carried in by a capture group is expanded too: ST runs
      // substituteParams on the group-resolved string.
      final script = PresetRegex.fromJson({
        'id': 'match-macro',
        'name': 'match macro',
        'regex': r'/\[(.*?)\]/g',
        'replacement': r'$1',
        'placement': [2],
      });

      final out = applyRegexes('[{{char}} waves]', 2, 1, [script], charCtx());
      expect(out, equals('Alise waves'));
    });

    test('variable macros in the replacement read the context vars', () {
      final script = PresetRegex.fromJson({
        'id': 'var-card',
        'name': 'var card',
        'regex': r'/\{LOC\}/g',
        'replacement': '{{getvar::location}}',
        'placement': [2],
      });

      final out = applyRegexes('{LOC}', 2, 1, [
        script,
      ], charCtx(sessionVars: {'location': 'Квартира бабы Нели'}));
      expect(out, equals('Квартира бабы Нели'));
    });

    test('trim strings are stripped from the spliced-in match, ST-style', () {
      // ST's filterString runs on the captured text that lands in the
      // replacement — never on parts of the message the script did not match.
      final script = PresetRegex.fromJson({
        'id': 'trim-card',
        'name': 'trim card',
        'regex': r'/\{TRK\|(.*?)\}/g',
        'replacement': r'<b>$1</b>',
        'trimStrings': ['noise'],
        'placement': [2],
      });

      final out = applyRegexes('noise {TRK|noise jacket} noise', 2, 1, [
        script,
      ], charCtx());

      expect(out, equals('noise <b> jacket</b> noise'));
    });

    test('trim strings themselves are macro-substituted', () {
      final script = PresetRegex.fromJson({
        'id': 'trim-macro',
        'name': 'trim macro',
        'regex': r'/\[(.*?)\]/g',
        'replacement': r'$1',
        'trimStrings': ['{{char}}: '],
        'placement': [2],
      });

      final out = applyRegexes('[Alise: hello]', 2, 1, [script], charCtx());
      expect(out, equals('hello'));
    });

    test('{{match}} is trimmed like ST\'s \$0', () {
      final script = PresetRegex.fromJson({
        'id': 'trim-match',
        'name': 'trim match',
        'regex': r'/<tag>.*?<\/tag>/g',
        'replacement': '[{{match}}]',
        'trimStrings': ['<tag>', '</tag>'],
        'placement': [2],
      });

      final out = applyRegexes('<tag>body</tag>', 2, 1, [script], charCtx());
      expect(out, equals('[body]'));
    });

    test('macroRules still drives macros in the find field', () {
      final script = PresetRegex.fromJson({
        'id': 'find-macro',
        'name': 'find macro',
        'regex': '/{{char}}/g',
        'replacement': 'CHAR',
        'macroRules': '1',
        'placement': [2],
      });

      final out = applyRegexes('Alise waves', 2, 1, [script], charCtx());
      expect(out, equals('CHAR waves'));
    });
  });

  group('RegexService — the replacement is applied as written', () {
    RegexApplyContext ctx() => const RegexApplyContext();

    PresetRegex card(String replaceString) => PresetRegex.fromJson({
      'id': 'card',
      'scriptName': 'Card',
      'findRegex': r'/\[\[CARD\|T=([^\]]*)\]\]/g',
      'replaceString': replaceString,
      'placement': [2],
      'isEnabled': true,
    });

    test("a JS string's \\n stays an escape, not a line break", () {
      const replace =
          r"<div>$1</div><script>box.textContent=lines.join('\n\n');"
          r'x.split(/\n|;;/);</script>';
      final out = applyRegexes('[[CARD|T=hi]]', 2, 2, [card(replace)], ctx());
      expect(
        out,
        r"<div>hi</div><script>box.textContent=lines.join('\n\n');"
        r'x.split(/\n|;;/);</script>',
      );
    });

    test('a CSS escape is not read as a backreference', () {
      const replace =
          r'<i class="x">$1</i><style>.x:after{content:"\2715"}</style>';
      final out = applyRegexes('[[CARD|T=hi]]', 2, 2, [card(replace)], ctx());
      expect(
        out,
        r'<i class="x">hi</i><style>.x:after{content:"\2715"}</style>',
      );
    });

    test(r'\u, \t and \\ stay as written', () {
      const replace = r'<script>/[Ѐ-ӿ]/.test("$1\t\\")</script>';
      final out = applyRegexes('[[CARD|T=hi]]', 2, 2, [card(replace)], ctx());
      expect(out, r'<script>/[Ѐ-ӿ]/.test("hi\t\\")</script>');
    });

    test(r'$1, $<name> and {{match}} still resolve', () {
      final script = PresetRegex.fromJson({
        'id': 'refs',
        'scriptName': 'Refs',
        'findRegex': r'/\[\[(?<k>[A-Z]+)\|([^\]]*)\]\]/g',
        'replaceString': r'[$2|$<k>|{{match}}]',
        'placement': [2],
        'isEnabled': true,
      });
      final out = applyRegexes('[[AB|cd]]', 2, 2, [script], ctx());
      expect(out, '[cd|AB|[[AB|cd]]]');
    });
  });

  group('the u flag', () {
    PresetRegex script(String find, String replace) => PresetRegex.fromJson({
      'id': 'u',
      'scriptName': 'u',
      'findRegex': find,
      'replaceString': replace,
      'placement': [2],
      'isEnabled': true,
    });

    test('Unicode property classes run on Cyrillic', () {
      // A SillyTavern script written with `/…/gu`. Without `u` the pattern
      // does not compile, and the script quietly did nothing.
      final out = applyRegexes('Привет мир', 2, 2, [
        script(r'/\p{Lu}\p{Ll}+/gu', r'[$0]'),
      ], const RegexApplyContext());
      expect(out, '[Привет] мир');
    });

    test('a dot matches a whole emoji, as in JavaScript', () {
      final out = applyRegexes('😀', 2, 2, [
        script(r'/^.$/u', 'one'),
      ], const RegexApplyContext());
      expect(out, 'one');
    });
  });
}
