import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';

MacroResult _run(
  String text, {
  Map<String, String> vars = const {},
  Map<String, String> globals = const {},
}) => replaceMacros(
  text,
  MacroContext(
    charName: 'Arthur',
    userName: 'Guin',
    charId: 'c',
    sessionId: 's',
    sessionVars: vars,
    globalVars: globals,
  ),
);

void main() {
  group('variable shorthand (ST macros 2.0)', () {
    test('.name reads a chat variable, \$name a global one', () {
      final r = _run(
        '{{.mood}}/{{\$season}}/[{{.missing}}]',
        vars: {'mood': 'calm'},
        globals: {'season': 'winter'},
      );
      expect(r.text, 'calm/winter/[]');
    });

    test('= sets, and the value resolves its own macros', () {
      final r = _run('{{.who = {{user}} }}{{.who}}');
      expect(r.text, 'Guin');
      expect(r.sessionVars['who'], 'Guin');
      expect(r.varsChanged, isTrue);
    });

    test('++ and -- return the new value', () {
      final r = _run('{{.n++}} {{.n++}} {{.n--}}');
      expect(r.text, '1 2 1');
      expect(r.sessionVars['n'], '1');
    });

    test('+= adds numbers, joins text; -= subtracts', () {
      final r = _run(
        '{{.hp += 5}}{{.hp -= 2}}{{.hp}} {{.log += a}}{{.log += b}}{{.log}}',
        vars: {'hp': '10'},
      );
      expect(r.text, '13 ab');
    });

    test('|| and ?? fall back; ||= and ??= also store', () {
      final r = _run(
        '{{.off || none}} {{.off ?? none}} {{.gone ?? none}} '
        '{{.x ||= 4}}{{.x}} {{.off ??= 9}}',
        vars: {'off': '0'},
      );
      expect(r.text, 'none 0 none 44 0');
      expect(r.sessionVars['x'], '4');
    });

    test('comparisons print true / false', () {
      final r = _run(
        '{{.tense == past}} {{.tense != past}} {{.n > 2}} {{.n <= 2}} '
        '{{.tense > 1}}',
        vars: {'tense': 'past', 'n': '3'},
      );
      expect(r.text, 'true false true false false');
    });

    test('a name may hold - and _ but not end in -', () {
      final r = _run(
        '{{.my-var--}}{{.my_var2}}',
        vars: {'my-var': '5', 'my_var2': 'ok'},
      );
      expect(r.text, '4ok');
    });

    test('text that is not a shorthand is left alone', () {
      expect(
        _run('{{.5}} {{. x}} {{.x++ 3}}').text,
        '{{.5}} {{. x}} {{.x++ 3}}',
      );
    });

    test('global shorthand writes the global scope', () {
      final r = _run('{{\$runs++}}', globals: {'runs': '2'});
      expect(r.text, '3');
      expect(r.globalVars['runs'], '3');
      expect(r.sessionVars.containsKey('runs'), isFalse);
    });
  });

  group('{{if}} with variables', () {
    test('{{if .name}} reads the variable', () {
      const text = '{{if .hud}}HUD{{else}}none{{/if}}';
      expect(_run(text, vars: {'hud': 'on'}).text, 'HUD');
      expect(_run(text, vars: {'hud': 'off'}).text, 'none');
      expect(_run(text).text, 'none');
      expect(_run('{{if !\$g}}no g{{/if}}').text, 'no g');
    });

    test('a comparison decides the branch', () {
      const text = '{{if {{.tense == past}}}}was{{else}}is{{/if}}';
      expect(_run(text, vars: {'tense': 'past'}).text, 'was');
      expect(_run(text, vars: {'tense': 'present'}).text, 'is');
    });

    test('"off" is falsy like in ST', () {
      expect(_run('{{if off}}x{{else}}y{{/if}}').text, 'y');
    });
  });

  group('ST variable macros', () {
    test('addvar adds, joins, or pushes onto a JSON array', () {
      final r = _run(
        '{{addvar::n::2}}{{addvar::n::3}}{{addvar::t::a}}{{addvar::t::1}}'
        '{{addvar::list::c}}',
        vars: {'list': '["a","b"]'},
      );
      expect(r.text, '');
      expect(r.sessionVars['n'], '5');
      expect(r.sessionVars['t'], 'a1');
      expect(r.sessionVars['list'], '["a","b","c"]');
    });

    test('incvar / decvar and their global versions', () {
      final r = _run(
        '{{incvar::a}}{{incvar::a}}{{decvar::a}} {{incglobalvar::g}}',
        globals: {'g': '1.5'},
      );
      expect(r.text, '121 2.5');
    });

    test('hasvar, varexists and deletevar', () {
      final r = _run(
        '{{hasvar::a}} {{varexists::b}} {{deletevar::a}}{{hasvar::a}} '
        '{{hasglobalvar::g}}{{flushglobalvar::g}}{{globalvarexists::g}}',
        vars: {'a': ''},
        globals: {'g': '1'},
      );
      expect(r.text, 'true false false truefalse');
      expect(r.sessionVars.containsKey('a'), isFalse);
      expect(r.globalVars.containsKey('g'), isFalse);
    });

    test('getvarkey / setvarkey index arrays and objects', () {
      final r = _run(
        '{{setvarkey::stats::hp::10}}{{setvarkey::inv::1::sword}}'
        '{{getvarkey::stats::hp}} {{getvarkey::inv::1}} [{{getvarkey::inv::5}}] '
        '{{getvarindex::nested::a}}',
        vars: {'nested': '{"a":{"b":1}}'},
      );
      expect(r.sessionVars['stats'], '{"hp":"10"}');
      expect(r.sessionVars['inv'], '[null,"sword"]');
      expect(r.text, '10 sword [] {"b":1}');
    });

    test('getvar prints numbers the way JavaScript does', () {
      expect(_run('{{getvar::n}}', vars: {'n': '007.50'}).text, '7.5');
      expect(_run('{{getvar::t}}', vars: {'t': 'text'}).text, 'text');
    });

    test('scoped addvar takes the text up to its closing tag', () {
      final r = _run(
        '{{addvar::log}}one{{/addvar}}{{addvar::log}}two{{/addvar}}',
      );
      expect(r.sessionVars['log'], 'onetwo');
    });
  });
}
