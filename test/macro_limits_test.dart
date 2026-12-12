// Caps on what one macro may produce. Macros come from cards, lorebooks and
// presets other people wrote: without a cap `{{space::1000000000}}` builds a
// gigabyte string and `{{setvarkey::x::999999999::v}}` a billion-slot list.
// Past a cap the macro is clamped or left out, and the prompt build lists it
// so the reply can show a warning under the message.
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/macro_engine.dart';
import 'package:glaze_flutter/core/llm/macro_limits.dart';
import 'package:glaze_flutter/core/llm/prompt/prompt_result.dart';
import 'package:glaze_flutter/core/llm/st_variable_ops.dart';
import 'package:glaze_flutter/core/llm/context_calculator.dart';
import 'package:glaze_flutter/core/models/chat_message.dart';
import 'package:glaze_flutter/features/chat/bridge/chat_message_mapper.dart';
import 'package:glaze_flutter/features/chat/services/saved_message_writer.dart';
import 'package:glaze_flutter/features/chat/widgets/macro_limit_sheet.dart';

({String text, Set<String> hits}) _run(String text) {
  final hits = <String>{};
  final out = collectMacroLimitHits(
    hits,
    () => replaceMacros(
      text,
      const MacroContext(
        charName: 'A',
        userName: 'U',
        charId: 'c',
        sessionId: 's',
      ),
    ),
  );
  return (text: out.text, hits: hits);
}

void main() {
  test('repeats within the cap are not reported', () {
    final r = _run('a{{space::3}}b{{newline::2}}c');
    expect(r.text, 'a   b\n\nc');
    expect(r.hits, isEmpty);
  });

  test('a repeat past the cap is clamped and reported', () {
    final r = _run('{{space::1000000000}}');
    expect(r.text.length, MacroLimits.maxRepeat);
    expect(r.hits, {'space'});
    // Too long to parse as an int is past the cap too.
    final huge = _run('{{newline::99999999999999999999999}}');
    expect(huge.text.length, MacroLimits.maxRepeat);
    expect(huge.hits, {'newline'});
  });

  test('a roll past the cap rolls to "" instead of looping or throwing', () {
    for (final formula in [
      '999999999d6',
      '1d5000000000',
      '99999999999999999999999d6',
      '2d6+99999999999999999999',
    ]) {
      final r = _run('[{{roll::$formula}}]');
      expect(r.text, '[]', reason: formula);
      expect(r.hits, {'roll'}, reason: formula);
    }
    final ok = _run('{{roll::2d6+3}}');
    expect(int.parse(ok.text), inInclusiveRange(5, 15));
    expect(ok.hits, isEmpty);
  });

  test('setvarkey refuses an array index past the cap', () {
    final r = _run(
      '{{setvarkey::x::999999999::v}}{{getvar::x}}|'
      '{{setvarkey::y::2::v}}{{getvar::y}}',
    );
    expect(r.text, '|[null,null,"v"]');
    expect(r.hits, {'setvarkey'});
  });

  test('outside a collector a hit is ignored', () {
    expect(
      replaceMacros(
        '{{space::5000}}',
        const MacroContext(
          charName: 'A',
          userName: 'U',
          charId: 'c',
          sessionId: 's',
        ),
      ).text.length,
      MacroLimits.maxRepeat,
    );
  });

  test('hits survive the isolate round trip and reach the swipe meta', () {
    final result = PromptResult(
      messages: const [],
      breakdown: TokenBreakdown(
        sourceTokens: const {},
        staticTotal: 0,
        historyBudget: 0,
        historyTokens: 0,
        totalTokens: 0,
        cutoffIndex: 0,
        trimmedHistory: const [],
      ),
      sessionVars: const {},
      globalVars: const {},
    ).withMacroLimitHits({'space', 'roll'});
    final back = PromptResult.fromJson(result.toJson());
    expect(back.macroLimitHits, ['space', 'roll']);

    final state = const SavedMessageWriter().writeAssistant(
      text: 'Hi',
      reasoning: null,
      currentSession: const ChatSession(
        id: 's',
        characterId: 'c',
        sessionIndex: 0,
      ),
      isAborted: () => false,
      macroLimitHits: back.macroLimitHits,
    );
    final message = state.session!.messages.last;
    expect(macroLimitHitsOf(message), ['space', 'roll']);
    expect(
      ChatMessageMapper.toMap(
        message,
        const ChatMessageMapperContext(isGenerating: false),
      )['macroLimitHit'],
      isTrue,
    );
  });

  group('numbers print like JavaScript', () {
    test('whole numbers past 2^63 keep their digits', () {
      expect(formatJsNumber(1e20), '100000000000000000000');
      expect(formatJsNumber(18446744073709551616), '18446744073709552000');
      expect(formatJsNumber(-1e20), '-100000000000000000000');
      // From 1e21 on, JS switches to exponent form.
      expect(formatJsNumber(1e21), '1e+21');
    });

    test('small values, fractions and -0', () {
      expect(formatJsNumber(3), '3');
      expect(formatJsNumber(-0.0), '0');
      expect(formatJsNumber(0.1 + 0.2), '0.30000000000000004');
      expect(formatJsNumber(1.5), '1.5');
    });

    test('addvar on a huge number', () {
      final r = _run(
        '{{setvar::n::100000000000000000000}}{{addvar::n::1}}'
        '{{getvar::n}}',
      );
      expect(r.text, '100000000000000000000');
    });
  });
}
