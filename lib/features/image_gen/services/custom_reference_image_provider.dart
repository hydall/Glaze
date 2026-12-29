import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/llm/transport/endpoint_normalizer.dart';
import '../image_gen_capabilities.dart';
import '../resold_novelai.dart';
import 'gemini_image_provider.dart';
import 'openai_image_provider.dart';
import 'openrouter_image_provider.dart';

/// The ways a service may take reference pictures.
enum ReferenceRoute {
  /// `models/{model}:generateContent`, pictures as `inlineData`.
  gemini,

  /// `/v1/chat/completions`, pictures as `image_url` parts.
  chat,

  /// `/v1/images/edits`, pictures as files of a form.
  edits,

  /// `/v1/images/generations` with an `image` field.
  generations,
}

/// Draws with reference pictures at an OpenAI-compatible address.
///
/// Which way takes the pictures depends on the service and the model: Gemini
/// image models often have no `/v1/images/edits` at all. The likeliest way is
/// tried first, the next one after a refusal, and the one that worked is
/// remembered until the app closes. `generations` comes last: a service that
/// does not know the `image` field may ignore it and draw a stranger.
class CustomReferenceImageProvider {
  static final _worked = <String, ReferenceRoute>{};

  Future<Uint8List> generate({
    required String endpoint,
    required String apiKey,
    required String model,
    required String prompt,
    required String size,
    // Asked for once more when the service refuses [size].
    String? fallbackSize,
    required String quality,
    required List<Map<String, String>> references,
    String? aspectRatio,
    CancelToken? cancelToken,
  }) async {
    final memo = '${EndpointNormalizer.baseUrl(endpoint)}|$model';
    final caps = geminiCapabilities(model);
    final aspect = _aspectRatio(aspectRatio, size, caps.aspectRatios);
    final images = [for (final it in references) it['image'] ?? ''];

    Future<Uint8List> draw(ReferenceRoute route) => switch (route) {
      ReferenceRoute.gemini => GeminiImageProvider().generate(
        // rout.my keeps the Gemini format under a path of its own.
        endpoint: isRoutmyEndpoint(endpoint)
            ? '${Uri.parse(EndpointNormalizer.baseUrl(endpoint)).origin}'
                  '/compatible'
            : endpoint,
        apiKey: apiKey,
        model: model,
        prompt: prompt,
        aspectRatio: aspect,
        imageSize: _imageSize(size, caps.imageSizes),
        referenceImages: references.take(caps.maxReferences).toList(),
        cancelToken: cancelToken,
      ),
      ReferenceRoute.chat => OpenRouterImageProvider().generate(
        endpoint: EndpointNormalizer.chatCompletionsUrl(endpoint),
        apiKey: apiKey,
        model: model,
        prompt: prompt,
        aspectRatio: aspect,
        imageSize: '',
        modalities: const ['image', 'text'],
        references: references,
        cancelToken: cancelToken,
      ),
      ReferenceRoute.edits || ReferenceRoute.generations =>
        OpenaiImageProvider(
          referencesInGenerations: route == ReferenceRoute.generations,
        ).generate(
          endpoint: endpoint,
          apiKey: apiKey,
          model: model,
          prompt: prompt,
          size: size,
          fallbackSize: fallbackSize,
          quality: quality,
          referenceImages: images,
          cancelToken: cancelToken,
        ),
    };

    Object? failure;
    StackTrace? failureStack;
    for (final route in _order(model, _worked[memo])) {
      try {
        final image = await draw(route);
        _worked[memo] = route;
        return image;
      } catch (error, stack) {
        if (!_refused(error)) rethrow;
        // "No such address" says nothing about the picture: the reason another
        // way gave is the one to show.
        if (failure == null || _isMissing(failure) && !_isMissing(error)) {
          failure = error;
          failureStack = stack;
        }
      }
    }
    Error.throwWithStackTrace(failure!, failureStack!);
  }

  static List<ReferenceRoute> _order(String model, ReferenceRoute? worked) => {
    ?worked,
    if (isRoutmyGeminiModel(model)) ReferenceRoute.gemini,
    if (isRoutmyGeminiModel(model)) ReferenceRoute.chat,
    ReferenceRoute.edits,
    ReferenceRoute.chat,
    ReferenceRoute.generations,
  }.toList();

  /// Whether the service turned the request down before drawing. An empty
  /// balance, a rate limit, an overload or a lost connection would meet any
  /// other way too, and a picture may already be paid for. So would a refused
  /// prompt.
  static bool _refused(Object error) {
    if (error is! DioException) return false;
    if (CancelToken.isCancel(error)) return false;
    final status = error.response?.statusCode;
    if (status == null) return _isWebPage(error);
    if (_moderation.hasMatch('${error.response?.data}')) return false;
    return status >= 400 &&
            status < 500 &&
            !const [402, 408, 429].contains(status) ||
        const [500, 501].contains(status) ||
        _isWebPage(error);
  }

  static final _moderation = RegExp(
    r'moderat|content[_ ]policy|content[_ ]filter|safety|prohibited|sensitive|nsfw',
    caseSensitive: false,
  );

  static bool _isMissing(Object error) =>
      error is DioException &&
      (const [404, 405].contains(error.response?.statusCode) ||
          _isWebPage(error));

  /// Some services answer an unknown address with their site and code 200.
  static bool _isWebPage(DioException error) => error.error is TypeError;

  /// [asked] or the ratio of [size], as the closest of [allowed].
  static String _aspectRatio(String? asked, String size, List<String> allowed) {
    final wanted = _ratio(asked, ':') ?? _ratio(size, 'x') ?? 1;
    double distance(String it) => (log(_ratio(it, ':')!) - log(wanted)).abs();
    return allowed.reduce((a, b) => distance(b) < distance(a) ? b : a);
  }

  static double? _ratio(String? text, String separator) {
    final sides = (text ?? '').split(separator).map(double.tryParse).toList();
    if (sides.length != 2) return null;
    final [width, height] = sides;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return width / height;
  }

  /// Null leaves the resolution to the model.
  static String? _imageSize(String size, List<String>? allowed) {
    final longest = size
        .split('x')
        .map((side) => int.tryParse(side) ?? 0)
        .reduce(max);
    final wanted = longest >= 3840
        ? '4K'
        : longest >= 2048
        ? '2K'
        : null;
    return allowed?.contains(wanted) ?? false ? wanted : null;
  }
}
