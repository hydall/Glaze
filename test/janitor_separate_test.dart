import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/catalog/services/janitor_separate.dart';

/// A synthetic JanitorAI `generateAlpha` payload: jailbreak prefix + character
/// persona + user persona + scenario + two concatenated lorebook entry blocks.
Map<String, dynamic> _payload() => {
      'model': 'test',
      'messages': [
        {
          'role': 'system',
          'content': '[Start a new chat][System: roleplay mode]\n'
              "<Aria's Persona>\n"
              'Aria is a knight of the northern keep. She is stoic and loyal.\n'
              "</Aria's Persona>\n"
              '<UserPersona>\n'
              'You are a traveling merchant named Cole.\n'
              '</UserPersona>\n'
              '<Scenario>\n'
              'A storm traps both travelers in a mountain inn.\n'
              '</Scenario>\n'
              'The Northern Keep is an ancient fortress carved into the cliffs. '
              'It has stood for a thousand winters.\n'
              '\n'
              'The Frostfang Blade is a legendary sword said to never dull. '
              'Only the worthy may wield it.',
        },
        {
          'role': 'assistant',
          'content': 'Aria nods at you from across the fire. "Cold night."',
        },
      ],
    };

void main() {
  group('janitor_separate', () {
    final payload = _payload();

    test('extractCard returns the character persona, not the user persona', () {
      final card = extractCard(payload);
      expect(card, contains('knight of the northern keep'));
      expect(card, isNot(contains('traveling merchant')));
    });

    test('extractCharName strips the possessive', () {
      expect(extractCharName(payload), 'Aria');
    });

    test('extractScenario / extractFirstMessage', () {
      expect(extractScenario(payload), contains('storm traps'));
      expect(extractFirstMessage(payload), contains('Cold night'));
    });

    test('separate isolates the lorebook text and splits into blocks', () {
      final sep = separate(payload, extractCard(payload));

      // Wrappers gone.
      expect(sep.lorebookText, isNot(contains('Persona')));
      expect(sep.lorebookText, isNot(contains('Scenario')));
      expect(sep.lorebookText, isNot(contains('Start a new chat')));
      expect(sep.lorebookText, isNot(contains('traveling merchant')));

      // Lorebook content kept.
      expect(sep.lorebookText, contains('Northern Keep'));
      expect(sep.lorebookText, contains('Frostfang Blade'));

      // Two distinct entry blocks.
      expect(sep.entries.length, 2);
      expect(sep.entries[0], contains('Northern Keep'));
      expect(sep.entries[1], contains('Frostfang Blade'));

      // Wrapper blocks were recorded as removed.
      final labels = sep.removed.map((r) => r.label).toSet();
      expect(labels, containsAll(<String>['jailbreak', 'card', 'userPersona', 'scenario']));
    });

    test('getSystemContent returns empty for a payload without a system msg', () {
      expect(getSystemContent(<String, dynamic>{'messages': <dynamic>[]}), '');
      expect(getSystemContent(const <String, dynamic>{}), '');
    });

    test('separate subtracts public-lorebook entry contents', () {
      // The Northern Keep entry is a PUBLIC lorebook entry — passed verbatim, it
      // must be cut from the closed lorebook so it never leaks in twice.
      final sep = separate(payload, extractCard(payload), [
        'The Northern Keep is an ancient fortress carved into the cliffs. '
            'It has stood for a thousand winters.',
      ]);
      expect(sep.lorebookText, isNot(contains('Northern Keep')));
      // The genuinely closed entry survives.
      expect(sep.lorebookText, contains('Frostfang Blade'));
      expect(sep.removed.map((r) => r.label), contains('publicLorebook'));
    });

    test('public-entry subtraction tolerates whitespace and glyph variants', () {
      // Same entry with collapsed whitespace and a curly apostrophe / en dash.
      final sep = separate(payload, extractCard(payload), [
        'The   Northern Keep is an ancient fortress carved into the cliffs.\n'
            'It has stood for a thousand winters.',
      ]);
      expect(sep.lorebookText, isNot(contains('Northern Keep')));
    });

    // A public *script* has no readable entries until an LLM converts it, which
    // can happen after the capture — so the same subtraction has to work on
    // already-isolated text.
    test('withoutPublicEntries cuts entries out of isolated text', () {
      final sep = separate(payload, extractCard(payload));
      expect(sep.lorebookText, contains('Northern Keep'));

      final scrubbed = withoutPublicEntries(sep.lorebookText, [
        'The Northern Keep is an ancient fortress carved into the cliffs. '
            'It has stood for a thousand winters.',
      ]);

      expect(scrubbed, isNot(contains('Northern Keep')));
      expect(scrubbed, contains('Frostfang Blade'));
      expect(scrubbed, isNot(contains('\n\n\n')));
    });

    test('withoutPublicEntries leaves the text alone with nothing to cut', () {
      final sep = separate(payload, extractCard(payload));
      expect(withoutPublicEntries(sep.lorebookText, const []), sep.lorebookText);
    });
  });

  group('restoreMacros', () {
    test('swaps the baked character name back to {{char}}', () {
      final out = restoreMacros(
        'Aria draws her sword. Aria is loyal.',
        charNames: ['Aria'],
      );
      expect(out, '{{char}} draws her sword. {{char}} is loyal.');
    });

    test('swaps the baked persona name back to {{user}}', () {
      final out = restoreMacros(
        'Aria bows to Cole.',
        charNames: ['Aria'],
        userName: 'Cole',
      );
      expect(out, '{{char}} bows to {{user}}.');
    });

    test('a longer name wins over the shorter one it contains', () {
      final out = restoreMacros(
        'Aria Blackwood signs the letter.',
        charNames: ['Aria', 'Aria Blackwood'],
      );
      expect(out, '{{char}} signs the letter.');
    });

    test('very short names are left alone', () {
      // "Al" would match inside "Always", "also", "already"…
      final out = restoreMacros('Al always arrives early.', charNames: ['Al']);
      expect(out, 'Al always arrives early.');
    });

    test('no names to swap leaves the text untouched', () {
      const text = 'Nothing to substitute here.';
      expect(restoreMacros(text), text);
      expect(restoreMacros(text, charNames: ['', '  ']), text);
    });
  });

  group('stripJanitorCredit', () {
    test('drops the credit on its own line', () {
      final out = stripJanitorCredit(
        'Aria is a knight.\n\ncreated by Some Author 2026© on janitorai.com\n\nShe is loyal.',
      );
      expect(out, 'Aria is a knight.\n\nShe is loyal.');
    });

    test('drops a decorated trailing credit', () {
      final out = stripJanitorCredit(
        'Aria is a knight.\n*(Created by xX_author_Xx 2026© on janitor.ai.com)*',
      );
      expect(out, 'Aria is a knight.');
    });

    test('drops an inline credit and keeps the rest of the line', () {
      final out = stripJanitorCredit(
        'Aria is a knight. created by Bob (c) 2025 on https://janitorai.com/ She is loyal.',
      );
      expect(out, 'Aria is a knight. She is loyal.');
    });

    test('leaves text without a credit untouched', () {
      const text = 'Aria was created by the gods on Mount Olympus.\n\n\nEnd.';
      expect(stripJanitorCredit(text), text);
    });
  });

  group('user-turn lore', () {
    Map<String, dynamic> turn(String user, {String system = ''}) => {
          'messages': [
            {
              'role': 'system',
              'content': system.isEmpty
                  ? "<Alice's Persona>Plain character</Alice's Persona>"
                  : system,
            },
            {'role': 'user', 'content': user},
          ],
        };

    test('getUserContext reads only the leading <context> wrapper', () {
      expect(
        getUserContext(turn('<context>\nAlways active entry.\n</context>\nhi')),
        'Always active entry.',
      );
      expect(getUserContext(turn('typed <context>not injected</context>')), '');
    });

    test('getUserContext reads the latest user turn only', () {
      final payload = {
        'messages': [
          {'role': 'user', 'content': '<context>old</context>'},
          {'role': 'user', 'content': 'new message'},
        ],
      };
      expect(getUserContext(payload), '');
    });

    test('getUserAdditions takes what surrounds the sent text', () {
      expect(
        getUserAdditions(
            turn('injected before\n\nkeywords\n\ninjected after'), 'keywords'),
        'injected before\n\ninjected after',
      );
      expect(getUserAdditions(turn('keywords keywords'), 'keywords'), isNull);
      expect(getUserAdditions(turn('unrelated'), 'keywords'), isNull);
    });

    test('getUserAdditions drops the probe history line', () {
      expect(
        getUserAdditions(turn('lore\n\n{{user}}: .\n\nkeywords'), 'keywords'),
        'lore',
      );
      expect(getUserAdditions(turn('lore\n\n.\n\nkeywords'), 'keywords'),
          'lore');
    });

    test('getUserAdditions drops only the exact banned-words note', () {
      const note = 'SYSTEM NOTE: Do not include the following words/phrases '
          'in your output under any circumstances: "foo", "bar"';
      expect(getUserAdditions(turn('lore\n\nkeywords\n$note'), 'keywords'),
          'lore');
      expect(
        getUserAdditions(turn('lore\n\nkeywords\n$note\nother'), 'keywords'),
        'lore\n\n$note\nother',
      );
    });

    test('separate merges system and user-turn lore', () {
      final payload = turn(
        '<context>\nAlways active entry.\n\nTriggered entry.\n\n'
        'Public entry content to remove.\n</context>\n'
        '{{user}}: .\n\nkeywords',
      );
      final r = separate(
          payload, '', ['Public entry content to remove.'], 'keywords');
      expect(r.lorebookText, 'Always active entry.\n\nTriggered entry.');
      expect(r.entries, hasLength(2));
    });

    test('separate takes untagged lore around the sent text', () {
      final r = separate(turn('untagged lore\n\nkeywords'), '', const [],
          'keywords');
      expect(r.lorebookText, 'untagged lore');
    });

    test('separate falls back to <context> when the sent text is missing', () {
      final r = separate(turn('<context>\nEntry.\n</context>\nother text'),
          '', const [], 'keywords');
      expect(r.lorebookText, 'Entry.');
    });

    test('a block in both places is kept once', () {
      final r = separate(
        turn('<context>\nShared entry text here.\n</context>\nkeywords',
            system: "<A's Persona>x</A's Persona>\nShared entry text here."),
        '',
        const [],
        'keywords',
      );
      expect(r.lorebookText, 'Shared entry text here.');
    });

    test('a sent "." alone adds nothing', () {
      expect(separate(turn('.'), '', const [], '.').lorebookText, '');
    });
  });
}
