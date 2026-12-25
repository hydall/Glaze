import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_models.dart';
import 'package:glaze_flutter/features/image_gen/image_gen_settings_codec.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_account.dart';
import 'package:glaze_flutter/features/image_gen/services/novelai_anlas_guard.dart';
import 'package:glaze_flutter/features/image_gen/widgets/novelai_anlas_hero.dart';

class _Accounts extends NovelAIAccountService {
  _Accounts(this.result);

  FutureOr<NovelAIAccount> Function() result;
  int calls = 0;

  @override
  Future<NovelAIAccount> fetch(NovelAIImageSettings settings) async {
    calls++;
    return result();
  }
}

void main() {
  const opus = NovelAIAccount(tier: 3, active: true, v5Percent: 40);
  const free = NovelAIImageSettings(apiKey: 'k', neverSpendAnlas: true);

  late int drawn;
  setUp(() => drawn = 0);

  Future<String> run(
    NovelAIImageSettings settings,
    _Accounts accounts, {
    List<Map<String, String>> references = const [],
    String? aspect,
    CancelToken? cancelToken,
  }) => NovelAIAnlasGuard(accounts: accounts).run(
    settings: settings,
    references: references,
    instructionAspectRatio: aspect,
    cancelToken: cancelToken,
    generate: () async {
      drawn++;
      return 'image';
    },
  );

  Matcher blockedWith(String text) => throwsA(
    isA<NovelAIAnlasBlocked>().having((e) => '$e', 'message', contains(text)),
  );

  test('off: nothing is asked and nothing is stopped', () async {
    final accounts = _Accounts(() => const NovelAIAccount());
    await run(free.copyWith(neverSpendAnlas: false, steps: 50), accounts);
    expect((drawn, accounts.calls), (1, 0));
  });

  test('a free picture is drawn', () async {
    await run(free, _Accounts(() => opus));
    expect(drawn, 1);
  });

  test('a paid one is not requested', () async {
    Future<void> blocked(
      NovelAIImageSettings settings,
      NovelAIAccount account,
    ) => expectLater(
      run(settings, _Accounts(() => account)),
      blockedWith('imggen_nai_guard_blocked'),
    );
    await blocked(free, const NovelAIAccount(tier: 1, active: true));
    await blocked(free.copyWith(steps: 29), opus);
    await blocked(free.copyWith(width: 1024, height: 1536), opus);
    await blocked(
      free.copyWith(model: 'nai-diffusion-5-full'),
      const NovelAIAccount(tier: 3, active: true, v5Percent: 0),
    );
    expect(drawn, 0);
  });

  test('references are paid whatever the plan', () async {
    final accounts = _Accounts(() => opus);
    await expectLater(
      run(
        free,
        accounts,
        references: [
          {'image': 'x'},
        ],
      ),
      blockedWith('imggen_nai_guard_blocked'),
    );
    expect(accounts.calls, 0);
    // V4 takes no references, so none are sent.
    await run(
      free.copyWith(model: 'nai-diffusion-4-full'),
      accounts,
      references: [
        {'image': 'x'},
      ],
    );
    expect(drawn, 1);
  });

  test('the size asked for by the tag counts, not the saved one', () async {
    await run(
      free.copyWith(width: 1024, height: 1536),
      _Accounts(() => opus),
      aspect: '1:1',
    );
    expect(drawn, 1);
  });

  test('a bought V5 boost is free to use', () async {
    await run(
      free.copyWith(model: 'nai-diffusion-5-full'),
      _Accounts(
        () => const NovelAIAccount(
          tier: 3,
          active: true,
          v5Percent: 0,
          v5PurchasedPercent: 60,
        ),
      ),
    );
    expect(drawn, 1);
  });

  test('what cannot be checked is not drawn', () async {
    await expectLater(
      run(free, _Accounts(() => throw Exception('offline'))),
      blockedWith('imggen_nai_guard_unknown'),
    );
    await expectLater(
      run(
        free.copyWith(model: 'nai-diffusion-5-full'),
        _Accounts(() => const NovelAIAccount(tier: 3, active: true)),
      ),
      blockedWith('imggen_nai_guard_unknown'),
    );
    expect(drawn, 0);
  });

  test('pictures started together are checked one after another', () async {
    var left = 1;
    final accounts = _Accounts(
      () => NovelAIAccount(tier: 3, active: true, v5Percent: left),
    );
    final guard = NovelAIAnlasGuard(accounts: accounts);
    Future<String> draw() => guard.run(
      settings: free.copyWith(model: 'nai-diffusion-5-full'),
      references: const [],
      instructionAspectRatio: null,
      cancelToken: null,
      generate: () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        left = 0;
        return 'image';
      },
    );
    final first = draw();
    final second = expectLater(draw(), blockedWith('blocked'));
    expect(await first, 'image');
    await second;
  });

  test('a stopped picture is reported as cancelled', () async {
    final token = CancelToken()..cancel();
    await expectLater(
      run(free, _Accounts(() => opus), cancelToken: token),
      throwsA(predicate((e) => e is DioException && CancelToken.isCancel(e))),
    );
    expect(drawn, 0);
  });

  test('the setting is off by default and saved', () {
    const settings = ImageGenSettings(novelai: free);
    ImageGenSettings reload(ImageGenSettings s) =>
        ImageGenSettingsCodec.fromJson(ImageGenSettingsCodec.toJson(s));
    expect(reload(settings).novelai.neverSpendAnlas, isTrue);
    expect(
      ImageGenSettingsCodec.fromJson(const {}).novelai.neverSpendAnlas,
      isFalse,
    );
  });

  testWidgets('the card says that the next image is held back', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NovelAiAnlasHero(
            settings: ImageGenSettings(novelai: free.copyWith(steps: 40)),
            service: _Accounts(() => opus),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('imggen_nai_anlas_blocked'), findsOneWidget);
  });
}
