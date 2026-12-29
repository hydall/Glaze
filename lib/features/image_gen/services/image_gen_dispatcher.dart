import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/llm/transport/llm_capture_context.dart';
import '../../../core/llm/transport/llm_request_capture.dart';
import '../anime_tag_prompt.dart';
import '../image_gen_capabilities.dart';
import '../image_gen_models.dart';
import '../resold_novelai.dart';
import 'a1111_image_provider.dart';
import 'comfyui_image_provider.dart';
import 'custom_reference_image_provider.dart';
import 'ddt_novelai_image_provider.dart';
import 'gemini_image_provider.dart';
import 'image_prompt_builder.dart';
import 'image_gen_http.dart';
import 'image_seed.dart';
import 'naistera_image_provider.dart';
import 'novelai_anlas_guard.dart';
import 'novelai_image_provider.dart';
import 'openai_image_provider.dart';
import 'openrouter_image_provider.dart';
import 'routmy_image_provider.dart';
import 'tensor_art_image_provider.dart';
import 'xai_image_provider.dart';

/// Routes a prepared prompt + reference set to the configured provider client.
///
/// Everything prompt-shaped (style block, reference descriptions, critical
/// instruction) has already been applied by the caller; this class only knows
/// about endpoints, credentials and per-model parameter validation.
class ImageGenDispatcher {
  const ImageGenDispatcher();

  Future<Uint8List> generate({
    required ImageGenSettings settings,
    required String prompt,
    required List<Map<String, String>> references,
    required String llmEndpoint,
    required String llmApiKey,
    String? instructionAspectRatio,
    String? instructionImageSize,
    CancelToken? cancelToken,
    LlmCaptureContext? captureContext,
  }) async {
    settings = withDrawnSeed(settings, chatEndpoint: llmEndpoint);
    // Image providers talk to their own endpoints over Dio, so nothing in the
    // transport layer sees them: without this the turn that drew a picture
    // showed every request it made except the one that drew it.
    LlmRequestCapture.recordAuxiliary(
      stage: captureContext?.stage ?? 'image.generate',
      endpoint: _captureEndpoint(settings, llmEndpoint),
      model: _captureModel(settings),
      context: captureContext,
      messages: [
        {'role': 'prompt', 'content': prompt},
      ],
      params: {
        'apiType': settings.apiType.name,
        'seed': ?imageSeedOf(settings, chatEndpoint: llmEndpoint),
        'referenceCount': references.length,
        'aspectRatio': ?instructionAspectRatio,
        'imageSize': ?instructionImageSize,
      },
    );
    switch (settings.apiType) {
      case ImageGenApiType.openai:
        return _openai(
          settings,
          prompt,
          references,
          llmEndpoint,
          llmApiKey,
          instructionAspectRatio,
          cancelToken,
        );
      case ImageGenApiType.xai:
        return _xai(
          settings,
          prompt,
          references,
          instructionAspectRatio,
          instructionImageSize,
          cancelToken,
        );
      case ImageGenApiType.electronhub:
        return _electronhub(
          settings,
          prompt,
          references,
          instructionAspectRatio,
          cancelToken,
        );
      case ImageGenApiType.gemini:
        return _gemini(
          settings,
          prompt,
          references,
          llmEndpoint,
          llmApiKey,
          instructionAspectRatio,
          instructionImageSize,
          cancelToken,
        );
      case ImageGenApiType.openrouter:
        return _openrouter(
          settings,
          prompt,
          references,
          instructionAspectRatio,
          instructionImageSize,
          cancelToken,
        );
      case ImageGenApiType.naistera:
        return _naistera(
          settings,
          prompt,
          references,
          instructionAspectRatio,
          cancelToken,
        );
      case ImageGenApiType.routmy:
        return _routmy(
          settings,
          prompt,
          references,
          instructionAspectRatio,
          instructionImageSize,
          cancelToken: cancelToken,
        );
      case ImageGenApiType.a1111:
        return A1111ImageProvider().generate(
          settings: settings.a1111.copyWith(
            negativePrompt: resolveEffectiveNegativePrompt(
              settings.a1111.negativePrompt,
              settings,
            ),
          ),
          prompt: prompt,
          cancelToken: cancelToken,
        );
      case ImageGenApiType.novelai:
        return NovelAIAnlasGuard().run(
          settings: settings.novelai,
          references: references,
          instructionAspectRatio: instructionAspectRatio,
          cancelToken: cancelToken,
          generate: () => NovelAIImageProvider().generate(
            settings: settings.novelai.copyWith(
              negativePrompt: resolveEffectiveNegativePrompt(
                settings.novelai.negativePrompt,
                settings,
              ),
            ),
            prompt: prompt,
            references: references,
            instructionAspectRatio: instructionAspectRatio,
            cancelToken: cancelToken,
          ),
        );
      case ImageGenApiType.comfyui:
        return ComfyUiImageProvider().generate(
          settings: settings.comfyui.copyWith(
            negativePrompt: resolveEffectiveNegativePrompt(
              settings.comfyui.negativePrompt,
              settings,
            ),
          ),
          prompt: prompt,
          cancelToken: cancelToken,
        );
      case ImageGenApiType.tensorart:
        final config = settings.tensorart;
        return TensorArtImageProvider().generate(
          settings: config.copyWith(
            aspectRatio: _validOverride(
              instructionAspectRatio,
              TensorArtConstants.aspectRatios,
              config.aspectRatio,
            ),
            imageSize: _validOverride(
              instructionImageSize,
              TensorArtConstants.imageSizes,
              config.imageSize,
            ),
          ),
          prompt: prompt,
          references: references,
          cancelToken: cancelToken,
        );
    }
  }

  /// Best-effort address the request goes to. Providers with a fixed host of
  /// their own never use the chat or custom endpoint, and showing that one in
  /// the inspector pointed the reader at the wrong server.
  static String _captureEndpoint(
    ImageGenSettings settings,
    String llmEndpoint,
  ) => switch (settings.apiType) {
    ImageGenApiType.naistera => '${NaisteraConstants.baseUrl}/api/generate',
    ImageGenApiType.routmy => settings.routmyMirror.baseUrl,
    _ => settings.useSameEndpoint ? llmEndpoint : settings.customEndpoint,
  };

  /// Best-effort name of the model that will draw: each provider keeps its own
  /// field, and the capture is a diagnostic, not a contract.
  static String _captureModel(ImageGenSettings settings) =>
      switch (settings.apiType) {
        ImageGenApiType.naistera => settings.naisteraModel,
        ImageGenApiType.routmy => settings.routmyModel,
        ImageGenApiType.novelai => settings.novelai.model,
        ImageGenApiType.comfyui =>
          settings.comfyui.model.isEmpty
              ? settings.apiType.name
              : settings.comfyui.model,
        ImageGenApiType.tensorart =>
          settings.tensorart.toolName.isEmpty
              ? settings.apiType.name
              : settings.tensorart.toolName,
        _ =>
          settings.customModel.isEmpty
              ? settings.apiType.name
              : settings.customModel,
      };

  Future<Uint8List> _naistera(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
    CancelToken? cancelToken,
  ) {
    final model = settings.naisteraModel;
    final config = settings.naisteraGeneration;
    final isNovelAI = NaisteraConstants.isNovelAIModel(model);
    return NaisteraImageProvider().generate(
      apiKey: settings.naisteraApiKey,
      model: model,
      prompt: isNovelAI && config.qualityTags
          ? NaisteraConstants.withQualityTags(prompt, model)
          : prompt,
      aspectRatio: _validOverride(
        instructionAspectRatio,
        NaisteraConstants.aspectRatios,
        settings.naisteraAspectRatio,
      ),
      references: references.isEmpty ? null : references,
      supportsReferences: settings.naisteraSupportsReferences,
      negativePrompt: naisteraNegativePrompt(settings),
      parameters: isNovelAI
          ? settings.naisteraGenerationRules?.requestFields(
                  steps: config.steps,
                  sampler: config.sampler,
                  scale: config.scale,
                  cfgRescale: config.cfgRescale,
                ) ??
                const {}
          : const {},
      cancelToken: cancelToken,
    );
  }

  Future<Uint8List> _openai(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String llmEndpoint,
    String llmApiKey,
    String? instructionAspectRatio,
    CancelToken? cancelToken,
  ) {
    final endpoint = settings.useSameEndpoint
        ? llmEndpoint
        : settings.customEndpoint;
    final apiKey = settings.useSameEndpoint ? llmApiKey : settings.customApiKey;
    final model = settings.customModel.isEmpty
        ? 'dall-e-3'
        : settings.customModel;

    final resold = ResoldNovelAI.of(settings, chatEndpoint: endpoint);
    if (DdtNovelAIImageProvider.handles(endpoint, model)) {
      return DdtNovelAIImageProvider().generate(
        endpoint: endpoint,
        apiKey: apiKey,
        model: model,
        prompt: prompt,
        size:
            NovelAIConstants.sizeForAspect(instructionAspectRatio) ??
            NovelAIConstants.sizeWithinLimit(
              _effectiveSize(
                settings.openaiSize,
                settings.openaiCustomWidth,
                settings.openaiCustomHeight,
              ),
            ),
        negativePrompt: resold?.negativePrompt(settings) ?? '',
        cancelToken: cancelToken,
      );
    }

    final (size, fallbackSize) = resold == null
        ? _openAiSize(
            instructionAspectRatio,
            model,
            configured: settings.openaiSize,
            width: settings.openaiCustomWidth,
            height: settings.openaiCustomHeight,
          )
        : (
            _novelAISizeForAspect(instructionAspectRatio) ??
                _effectiveSize(
                  settings.openaiSize,
                  settings.openaiCustomWidth,
                  settings.openaiCustomHeight,
                ),
            null,
          );
    if (references.isNotEmpty && providerMaxReferences(settings) > 0) {
      return CustomReferenceImageProvider().generate(
        endpoint: endpoint,
        apiKey: apiKey,
        model: model,
        prompt: prompt,
        size: size,
        fallbackSize: fallbackSize,
        quality: settings.openaiQuality,
        references: references,
        aspectRatio: instructionAspectRatio,
        cancelToken: cancelToken,
      );
    }

    return _withModelFields(
      settings,
      resold,
      prompt,
      (text, fields) => OpenaiImageProvider().generate(
        endpoint: endpoint,
        apiKey: apiKey,
        model: model,
        prompt: text,
        size: size,
        fallbackSize: fallbackSize,
        quality: settings.openaiQuality,
        referenceImages: _imagesOf(references),
        extraFields: fields,
        cancelToken: cancelToken,
      ),
    );
  }

  Future<Uint8List> _xai(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
    String? instructionImageSize,
    CancelToken? cancelToken,
  ) {
    final config = settings.xai;
    return XaiImageProvider(baseUrl: config.endpoint).generate(
      apiKey: config.apiKey,
      model: config.model,
      prompt: prompt,
      aspectRatio: _validOverride(
        instructionAspectRatio,
        XaiConstants.aspectRatios,
        config.aspectRatio,
      ),
      // The tag writes `1K` / `2K`; xAI spells them lowercase.
      resolution: config.resolution == customImageSizeOption
          ? _effectiveSize(
              config.resolution,
              config.customWidth,
              config.customHeight,
            )
          : _validOverride(
              instructionImageSize?.toLowerCase(),
              XaiConstants.resolutions,
              config.resolution,
            ),
      quality: config.quality,
      references: references,
      cancelToken: cancelToken,
    );
  }

  Future<Uint8List> _electronhub(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
    CancelToken? cancelToken,
  ) {
    final config = settings.electronhub;
    final endpoint = config.endpoint.trim().isEmpty
        ? ElectronHubConstants.defaultEndpoint
        : config.endpoint.trim();

    final (size, fallbackSize) = _openAiSize(
      instructionAspectRatio,
      config.model,
      configured: config.size,
      width: config.customWidth,
      height: config.customHeight,
    );

    return _withModelFields(
      settings,
      null,
      prompt,
      // Electron Hub's /v1/images/edits takes a single `image` field only.
      (text, fields) =>
          OpenaiImageProvider(allowMultiImageField: false).generate(
            endpoint: endpoint,
            apiKey: config.apiKey,
            model: config.model,
            prompt: text,
            size: size,
            fallbackSize: fallbackSize,
            quality: config.quality,
            referenceImages: _imagesOf(references),
            extraFields: fields,
            cancelToken: cancelToken,
          ),
    );
  }

  Future<Uint8List> _gemini(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String llmEndpoint,
    String llmApiKey,
    String? instructionAspectRatio,
    String? instructionImageSize,
    CancelToken? cancelToken,
  ) {
    final endpoint = settings.useSameEndpoint
        ? llmEndpoint
        : settings.customEndpoint;
    final apiKey = settings.useSameEndpoint ? llmApiKey : settings.customApiKey;
    final model = settings.customModel.isEmpty
        ? GeminiConstants.defaultModel
        : settings.customModel;
    final caps = geminiCapabilities(model);

    return GeminiImageProvider().generate(
      endpoint: endpoint,
      apiKey: apiKey,
      googleKeyHeader: GeminiImageProvider.usesGoogleKeyHeader(
        endpoint: endpoint,
        preferGoogleHeader: settings.geminiGoogleKeyHeader,
      ),
      model: model,
      prompt: prompt,
      aspectRatio: _validOverride(
        instructionAspectRatio,
        caps.aspectRatios,
        settings.geminiAspectRatio,
      ),
      // Gemini 2.5 Flash Image has no imageSize parameter.
      imageSize: caps.imageSizes == null
          ? null
          : _resolveSize(
              override: instructionImageSize,
              allowed: caps.imageSizes!,
              configured: settings.geminiImageSize,
              width: settings.geminiCustomWidth,
              height: settings.geminiCustomHeight,
            ),
      referenceImages: references.take(caps.maxReferences).toList(),
      cancelToken: cancelToken,
    );
  }

  Future<Uint8List> _openrouter(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
    String? instructionImageSize,
    CancelToken? cancelToken,
  ) {
    final config = settings.openrouter;
    final caps = openRouterCapabilities(config.model);

    return OpenRouterImageProvider().generate(
      apiKey: config.apiKey,
      endpoint: config.endpoint,
      model: config.model,
      prompt: prompt,
      aspectRatio: _validOverride(
        instructionAspectRatio,
        caps.aspectRatios,
        config.aspectRatio,
      ),
      imageSize: caps.imageSizes == null
          ? ''
          : _resolveSize(
              override: instructionImageSize,
              allowed: caps.imageSizes!,
              configured: config.imageSize,
              width: config.customWidth,
              height: config.customHeight,
            ),
      references: references,
      cancelToken: cancelToken,
    );
  }

  Future<Uint8List> _routmy(
    ImageGenSettings settings,
    String prompt,
    List<Map<String, String>> references,
    String? instructionAspectRatio,
    String? instructionImageSize, {
    CancelToken? cancelToken,
  }) {
    // rout.my's Gemini image models live behind the Gemini-compatible route,
    // not `/v1/images/edits`; it takes inlineData references there.
    if (references.isNotEmpty && isRoutmyGeminiModel(settings.routmyModel)) {
      final caps = geminiCapabilities(settings.routmyModel);
      return GeminiImageProvider().generate(
        endpoint: '${settings.routmyMirror.baseUrl}/compatible',
        apiKey: settings.routmyApiKey,
        model: settings.routmyModel,
        prompt: prompt,
        aspectRatio: _validOverride(
          instructionAspectRatio,
          caps.aspectRatios,
          settings.routmyAspectRatio,
        ),
        imageSize: caps.imageSizes == null
            ? null
            : _resolveSize(
                override: instructionImageSize,
                allowed: caps.imageSizes!,
                configured: settings.routmyImageSize,
                width: settings.routmyCustomWidth,
                height: settings.routmyCustomHeight,
              ),
        referenceImages: references.take(caps.maxReferences).toList(),
        cancelToken: cancelToken,
      );
    }

    final images = _imagesOf(references);
    final resold = ResoldNovelAI.of(settings);
    return _withModelFields(
      settings,
      resold,
      prompt,
      (
        text,
        fields,
      ) => RoutmyImageProvider(baseUrl: settings.routmyMirror.baseUrl).generate(
        apiKey: settings.routmyApiKey,
        model: settings.routmyModel,
        // rout.my sends references without captions — name them in the prompt,
        // unless the model would draw the labels.
        prompt: providerReadsReferenceText(settings)
            ? imagePromptWithReferenceLabels(prompt, references)
            : text,
        extraFields: fields,
        aspectRatio: _validOverride(
          instructionAspectRatio,
          RoutMyConstants.aspectRatios,
          settings.routmyAspectRatio,
        ),
        imageSize: _resolveSize(
          override: instructionImageSize,
          allowed: RoutMyConstants.imageSizes,
          configured: settings.routmyImageSize,
          width: settings.routmyCustomWidth,
          height: settings.routmyCustomHeight,
        ),
        quality: settings.routmyQuality,
        referenceImages: images,
        supportsReferences: settings.routmySupportsReferences,
        cancelToken: cancelToken,
      ),
    );
  }

  static final _negativeField = RegExp('negative', caseSensitive: false);

  /// Draws with the fields a tag model takes: those of [resold] for NovelAI, a
  /// negative prompt for an anime checkpoint. A service that refuses them is
  /// asked again without, unless the user set some of them: a chosen setting is
  /// not dropped silently.
  static Future<Uint8List> _withModelFields(
    ImageGenSettings settings,
    ResoldNovelAI? resold,
    String prompt,
    Future<Uint8List> Function(String prompt, Map<String, Object> fields) draw,
  ) async {
    if (drawsWithAnimeTags(settings)) {
      final request = animeTagRequest(settings, prompt);
      try {
        return await draw(request.prompt, {
          'negative_prompt': request.negative,
        });
      } on DioException catch (e) {
        // The base negative is ours; one the user wrote is not dropped.
        final chosen =
            (settings.activeStyle?.negativePrompt.trim() ?? '').isNotEmpty;
        if (chosen || !isRefusedOver(e, _negativeField)) rethrow;
        return draw(request.prompt, const {});
      }
    }
    final (text, fields) =
        resold?.request(settings, prompt) ?? (prompt, const <String, Object>{});
    try {
      return await draw(text, fields);
    } on DioException catch (e) {
      final chosen =
          // A seed is always there by now: drawn, when none was chosen.
          settings.resoldNovelAI.copyWith(seed: -1) !=
              const NaisteraGenerationSettings() ||
          settings.resoldNovelAINegative.trim().isNotEmpty;
      if (fields.isEmpty ||
          chosen ||
          !const [400, 422].contains(e.response?.statusCode)) {
        rethrow;
      }
      return draw(prompt, const {});
    }
  }

  static String? _novelAISizeForAspect(String? aspect) {
    final size = NovelAIConstants.sizeForAspect(aspect);
    return size == null ? null : '${size.$1}x${size.$2}';
  }

  /// `size` on the OpenAI images API and the one to ask for when it is refused:
  /// the frame of a per-tag aspect ratio, or the configured size when the tag
  /// carried no ratio this model draws.
  static (String, String?) _openAiSize(
    String? instructionAspectRatio,
    String model, {
    required String configured,
    required int width,
    required int height,
  }) {
    final asked = imageSizeForAspect(instructionAspectRatio, model);
    return asked == null
        ? (_effectiveSize(configured, width, height), null)
        : (asked.size, asked.fallback);
  }

  static List<String>? _imagesOf(List<Map<String, String>> references) {
    final images = references
        .map((ref) => ref['image'] ?? '')
        .where((image) => image.isNotEmpty)
        .toList();
    return images.isEmpty ? null : images;
  }

  /// Accepts a per-tag override only when the provider/model allows it.
  static String _validOverride(
    String? override,
    List<String> allowed,
    String fallback,
  ) {
    final value = override?.trim();
    return value != null && allowed.contains(value) ? value : fallback;
  }

  /// The effective size: a valid per-tag override wins, then the manual
  /// `{width}x{height}` when the picker is on the "Custom" entry, then the
  /// configured preset.
  static String _resolveSize({
    required String? override,
    required List<String> allowed,
    required String configured,
    required int width,
    required int height,
  }) {
    final value = override?.trim();
    if (value != null && value.isNotEmpty && allowed.contains(value)) {
      return value;
    }
    return _effectiveSize(configured, width, height);
  }

  /// Expands the "Custom" sentinel into `{width}x{height}`; any other value
  /// passes through unchanged.
  static String _effectiveSize(String configured, int width, int height) =>
      configured == customImageSizeOption ? '${width}x$height' : configured;
}
