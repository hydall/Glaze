import 'dart:async';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';

import '../image_gen_models.dart';
import 'novelai_account.dart';

/// Why a picture was not requested. Shown on its error card as is.
class NovelAIAnlasBlocked implements Exception {
  const NovelAIAnlasBlocked(this.message);

  final String message;

  @override
  String toString() => message;
}

/// "Never spend Anlas": lets a NovelAI request through only when it is free.
class NovelAIAnlasGuard {
  NovelAIAnlasGuard({NovelAIAccountService? accounts})
    : _accounts = accounts ?? NovelAIAccountService();

  final NovelAIAccountService _accounts;

  /// Guarded pictures go one after another: each may use up what is left of
  /// the V5 allowance, and the next one has to see that.
  static Future<void> _last = Future<void>.value();

  /// Runs [generate] unless the picture costs Anlas, in which case it throws
  /// [NovelAIAnlasBlocked]. With the setting off it just runs it.
  Future<T> run<T>({
    required NovelAIImageSettings settings,
    required List<Map<String, String>> references,
    required String? instructionAspectRatio,
    required CancelToken? cancelToken,
    required Future<T> Function() generate,
  }) async {
    if (!settings.neverSpendAnlas) return generate();

    final previous = _last;
    final done = Completer<void>();
    _last = done.future;
    try {
      await previous;
      _throwIfCancelled(cancelToken);
      await _check(settings, references, instructionAspectRatio);
      _throwIfCancelled(cancelToken);
      return await generate();
    } finally {
      done.complete();
    }
  }

  Future<void> _check(
    NovelAIImageSettings settings,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
  ) async {
    // References are paid on every plan, no need to ask.
    if (NovelAIConstants.supportsReferences(settings.model) &&
        references.any((ref) => (ref['image'] ?? '').isNotEmpty)) {
      throw _blocked('imggen_nai_guard_refs'.tr());
    }

    final NovelAIAccount account;
    try {
      account = await _accounts.fetch(settings);
    } catch (_) {
      throw NovelAIAnlasBlocked('imggen_nai_guard_unknown'.tr());
    }
    final size =
        NovelAIConstants.sizeForAspect(instructionAspectRatio) ??
        (settings.width, settings.height);
    final reasons = novelAIAnlasReasons(
      model: settings.model,
      width: size.$1,
      height: size.$2,
      steps: settings.steps,
      account: account,
    );
    if (reasons.isNotEmpty) {
      throw _blocked(
        reasons
            .map(
              (reason) => novelAIAnlasReasonText(
                reason,
                width: size.$1,
                height: size.$2,
                steps: settings.steps,
              ),
            )
            .join('. '),
      );
    }
    if (NovelAIConstants.isV5(settings.model) && !account.knowsV5Allowance) {
      throw NovelAIAnlasBlocked('imggen_nai_guard_unknown'.tr());
    }
  }

  static NovelAIAnlasBlocked _blocked(String reason) => NovelAIAnlasBlocked(
    'imggen_nai_guard_blocked'.tr(namedArgs: {'reason': reason}),
  );

  static void _throwIfCancelled(CancelToken? token) {
    final error = token?.cancelError;
    if (error != null) throw error;
  }
}
