import 'dart:math' as math;

import '../image_gen_capabilities.dart';
import '../image_gen_constants.dart';
import '../image_gen_models.dart';

/// The ratio the active service is asked for: the one in the image tag, or the
/// configured one without it. Null for a service that takes a size instead.
/// rout.my draws [withReferences] through another route of its Gemini models.
String? sentAspectRatio(
  ImageGenSettings s,
  String? asked, {
  required bool withReferences,
}) => switch (s.apiType) {
  ImageGenApiType.naistera => fitAspectRatio(
    asked,
    NaisteraConstants.aspectRatios,
    s.naisteraAspectRatio,
  ),
  ImageGenApiType.xai => fitAspectRatio(
    asked,
    XaiConstants.aspectRatios,
    s.xai.aspectRatio,
  ),
  ImageGenApiType.gemini => fitAspectRatio(
    asked,
    geminiCapabilities(
      s.customModel.isEmpty ? GeminiConstants.defaultModel : s.customModel,
    ).aspectRatios,
    s.geminiAspectRatio,
  ),
  ImageGenApiType.openrouter => fitAspectRatio(
    asked,
    openRouterCapabilities(s.openrouter.model).aspectRatios,
    s.openrouter.aspectRatio,
  ),
  ImageGenApiType.routmy => fitAspectRatio(
    asked,
    withReferences && isRoutmyGeminiModel(s.routmyModel)
        ? geminiCapabilities(s.routmyModel).aspectRatios
        : RoutMyConstants.aspectRatios,
    s.routmyAspectRatio,
  ),
  ImageGenApiType.tensorart => fitAspectRatio(
    asked,
    TensorArtConstants.aspectRatios,
    s.tensorart.aspectRatio,
  ),
  _ => null,
};

/// [asked] when the service takes it, else the closest of [allowed]: a page
/// asked for as 3:4 must not come out in a landscape [configured] ratio. A
/// value that is no ratio at all leaves [configured].
String fitAspectRatio(String? asked, List<String> allowed, String configured) {
  final value = (asked ?? '').trim();
  if (allowed.contains(value)) return value;
  final shape = _shape(value);
  if (shape == null) return configured;

  var closest = configured;
  var distance = double.infinity;
  for (final ratio in allowed) {
    final other = _shape(ratio);
    if (other == null) continue;
    final away = (shape - other).abs();
    if (away < distance) (closest, distance) = (ratio, away);
  }
  return closest;
}

/// Logarithm of width by height, so 1:2 and 2:1 are equally far from 1:1.
double? _shape(String ratio) {
  final match = RegExp(r'^(\d+)\s*:\s*(\d+)$').firstMatch(ratio);
  if (match == null) return null;
  final width = int.parse(match.group(1)!);
  final height = int.parse(match.group(2)!);
  return width == 0 || height == 0 ? null : math.log(width / height);
}
