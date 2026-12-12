import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';
import 'package:glaze_flutter/core/llm/st_macros.dart';

const _chat = [
  StChatEntry(role: 'assistant', text: 'Hello.', swipeCount: 1),
  StChatEntry(role: 'user', text: 'Hi there', timestamp: 0),
  StChatEntry(role: 'system', text: 'narration'),
  StChatEntry(
    role: 'assistant',
    text: 'How are you?',
    swipeCount: 3,
    swipeIndex: 1,
  ),
];

String _run(String text, [StMacroValues st = const StMacroValues()]) =>
    replaceMacros(
      text,
      MacroContext(
        charName: 'Arthur',
        userName: 'Guin',
        charId: 'c',
        sessionId: 's',
        st: st,
      ),
    ).text;

void main() {
  group('utility macros', () {
    test('space, newline, noop, reverse, comment', () {
      expect(_run('a{{space}}b{{space::3}}c'), 'a b   c');
      expect(_run('a{{newline}}b{{newline::2}}c'), 'a\nb\n\nc');
      expect(_run('[{{noop}}{{comment::hidden}}{{banned "x"}}]'), '[]');
      expect(_run('{{reverse::abc}} {{reverse: x y}}'), 'cba y x');
    });

    test('arguments also come after : or a space, and nest', () {
      expect(_run('{{reverse:{{user}}}}'), 'niuG');
      expect(_run('{{setvar::n::4}}{{newline {{getvar::n}}}}|'), '\n\n\n\n|');
    });

    test('scoped trim trims its content', () {
      expect(_run('[{{trim}}\n   text\n{{/trim}}]'), '[text]');
    });

    test('roll accepts XdY±Z and a bare number; nonsense gives ""', () {
      expect(int.parse(_run('{{roll::2d6+3}}')), inInclusiveRange(5, 15));
      expect(int.parse(_run('{{roll 20}}')), inInclusiveRange(1, 20));
      expect(_run('[{{roll::banana}}]'), '[]');
    });

    test('random and pick read a comma list', () {
      expect(['a', 'b,c'], contains(_run(r'{{random::a, b\,c}}')));
      expect(['x', 'y'], contains(_run('{{pick::x,y}}')));
      expect(_run('{{pick::x,y}}'), _run('{{pick::x,y}}'));
    });
  });

  group('chat macros', () {
    const st = StMacroValues(chat: _chat);

    test('last messages, ids and swipes', () {
      expect(_run('{{lastMessage}}|{{lastMessageId}}', st), 'How are you?|3');
      expect(
        _run('{{lastUserMessage}}|{{lastCharMessage}}', st),
        'Hi there|How are you?',
      );
      expect(_run('{{lastSwipeId}}/{{currentSwipeId}}', st), '3/2');
      expect(_run('{{allChatRange}}', st), '0-3');
    });

    test('an empty chat gives empty values', () {
      expect(_run('[{{lastMessage}}{{lastMessageId}}{{lastSwipeId}}]'), '[]');
    });

    test('a hidden message is not the last user message', () {
      const hidden = StMacroValues(
        chat: [
          StChatEntry(role: 'user', text: 'seen'),
          StChatEntry(role: 'user', text: 'hidden', hidden: true),
        ],
      );
      expect(_run('{{lastUserMessage}}', hidden), 'seen');
      expect(_run('{{lastMessage}}', hidden), 'hidden');
    });

    test('a macro reads the chat inside setvar too', () {
      expect(
        _run('{{setvar::m::{{lastMessage}}}}{{getvar::m}}', st),
        'How are you?',
      );
    });
  });

  group('card and model macros', () {
    const st = StMacroValues(
      charPrompt: 'Be Arthur.',
      charInstruction: 'Stay in character.',
      charDepthPrompt: 'depth note',
      creatorNotes: 'by me',
      firstMessage: 'Greetings.',
      alternateGreetings: ['Hey.', 'Yo.'],
      charVersion: '2.1',
      mesExamplesRaw: '<START>\nraw',
      systemPrompt: 'Be Arthur.',
      model: 'some-model',
      maxContext: 32000,
      maxResponse: 1500,
    );

    test('card fields', () {
      expect(
        _run(
          '{{charPrompt}}|{{charInstruction}}|{{charDepthPrompt}}|'
          '{{creatorNotes}}|{{charVersion}}|{{version}}|{{mesExamplesRaw}}',
          st,
        ),
        'Be Arthur.|Stay in character.|depth note|by me|2.1|2.1|<START>\nraw',
      );
      expect(
        _run('{{greeting}}|{{charFirstMessage::2}}|[{{greeting::9}}]', st),
        'Greetings.|Yo.|[]',
      );
    });

    test('model and token budget', () {
      expect(
        _run('{{model}} {{maxContext}} {{maxResponse}} {{maxPrompt}}', st),
        'some-model 32000 1500 30500',
      );
    });

    test('group names fall back to the character and the user', () {
      expect(
        _run('{{group}}|{{charIfNotGroup}}|{{notChar}}'),
        'Arthur|Arthur|Guin',
      );
    });

    test('{{if}} resolves a bare macro name', () {
      expect(
        _run('{{if charVersion}}v{{charVersion}}{{else}}none{{/if}}', st),
        'v2.1',
      );
      expect(_run('{{if charVersion}}v{{else}}none{{/if}}'), 'none');
    });

    test(
      'instruct and context-template macros are empty in chat completion',
      () {
        expect(
          _run('[{{instructUserPrefix}}{{chatStart}}{{exampleSeparator}}]'),
          '[]',
        );
      },
    );
  });

  group('{{if}} whitespace', () {
    test('the chosen branch is trimmed and dedented', () {
      expect(
        _run('[{{if 1}}\n    line one\n      line two\n{{/if}}]'),
        '[line one\n  line two]',
      );
    });

    test('{{#if}} keeps the whitespace', () {
      expect(_run('[{{#if 1}}\n x \n{{/if}}]'), '[\n x \n]');
    });
  });

  group('time macros', () {
    test('date and time use moment\'s English LL and LT', () {
      final at = DateTime(2026, 12, 3, 15, 5);
      String r(String name, [List<String> args = const []]) => resolveStMacro(
        name,
        args,
        StMacroValues.empty,
        charName: 'A',
        userName: 'U',
        now: at,
        random: Random(1),
      )!;
      expect(r('date'), 'December 3, 2026');
      expect(r('time'), '3:05 PM');
      expect(r('time', ['UTC+0']), formatLT(at.toUtc()));
    });

    test('idleDuration humanizes the time since the user last wrote', () {
      final now = DateTime.fromMillisecondsSinceEpoch(3 * 3600 * 1000);
      expect(
        resolveStMacro(
          'idleDuration',
          const [],
          const StMacroValues(chat: _chat),
          charName: 'A',
          userName: 'U',
          now: now,
        ),
        '3 hours',
      );
    });

    test('timeDiff and humanize follow moment', () {
      expect(
        _run('{{timeDiff::2023-01-01 12:00:00::2023-01-01 15:00:00}}'),
        '3 hours ago',
      );
      expect(humanizeDuration(const Duration(seconds: 30)), 'a few seconds');
      expect(humanizeDuration(const Duration(minutes: 1)), 'a minute');
      expect(humanizeDuration(const Duration(hours: 30)), 'a day');
      expect(humanizeDuration(const Duration(days: 40)), 'a month');
      expect(humanizeDuration(const Duration(days: 400)), 'a year');
    });

    test('datetimeformat knows the L tokens and [literal] text', () {
      final out = _run('{{datetimeformat::[Year] YYYY}}');
      expect(out, 'Year ${DateTime.now().year}');
    });
  });
}
