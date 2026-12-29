/// Model classification and per-model capability tables.
///
/// Ported from https://github.com/0xl0cal/sillyimages (`src/providers.js`):
/// which models accept reference images, how many, which `aspect_ratio` /
/// `image_size` values they understand, and how `quality` has to be spelled.
library;

import 'image_gen_models.dart';
import 'novelai_prompt.dart';

/// Capabilities of one image model.
class ImageModelCaps {
  const ImageModelCaps({
    required this.maxReferences,
    required this.imageSizes,
    required this.aspectRatios,
  });

  final int maxReferences;

  /// `null` — the model does not accept an image-size parameter, so it must
  /// not be sent (Gemini 2.5 Flash Image, FLUX via OpenRouter).
  final List<String>? imageSizes;
  final List<String> aspectRatios;
}

// ───────────────────────── Gemini ─────────────────────────

/// `gemini-nano-banana-3` | `gemini-nano-banana-2.1` | `gemini-3.1-flash-image`
/// | `gemini-3-pro-image` | `gemini-2.5-flash-image` | `unknown` (proxy alias with a custom id — optimistic defaults).
String classifyGeminiImageModel(String? modelId) {
  var id = (modelId ?? '').toLowerCase().trim();
  if (id.isEmpty) return 'unknown';
  // Catalog ids from proxies (rout.my, OpenRouter) carry the vendor prefix.
  final slash = id.indexOf('/');
  if (slash >= 0) id = id.substring(slash + 1);

  if (id.startsWith('gemini-3.1-flash-image')) return 'gemini-3.1-flash-image';
  if (id.startsWith('gemini-3-pro-image')) return 'gemini-3-pro-image';
  if (id.startsWith('gemini-2.5-flash-image')) return 'gemini-2.5-flash-image';

  // Google's own ids since 2.1, and proxy aliases, most specific first.
  if (_nanoBanana3.hasMatch(id)) return 'gemini-nano-banana-3';
  if (id.contains('nano-banana-2.1') || id.contains('nano banana 2.1')) {
    return 'gemini-nano-banana-2.1';
  }
  if (id.contains('nano-banana-2') || id.contains('nano banana 2')) {
    return 'gemini-3.1-flash-image';
  }
  if (id.contains('nano-banana-pro') || id.contains('nano banana pro')) {
    return 'gemini-3-pro-image';
  }
  if (id.contains('nano-banana') || id.contains('nano banana')) {
    return 'gemini-2.5-flash-image';
  }
  return 'unknown';
}

final _nanoBanana3 = RegExp(r'nano[- ]banana[- ]3(?!\d)');

const _wideAspectRatios = [
  '1:1',
  '2:3',
  '3:2',
  '3:4',
  '4:3',
  '4:5',
  '5:4',
  '9:16',
  '16:9',
  '21:9',
  '1:4',
  '4:1',
  '1:8',
  '8:1',
];

const _geminiCaps = <String, ImageModelCaps>{
  'gemini-nano-banana-3': ImageModelCaps(
    maxReferences: 14,
    imageSizes: ['1K', '2K', '4K', '8K'],
    aspectRatios: _wideAspectRatios,
  ),
  'gemini-nano-banana-2.1': ImageModelCaps(
    maxReferences: 14,
    imageSizes: ['1K', '2K', '4K'],
    aspectRatios: _wideAspectRatios,
  ),
  'gemini-3.1-flash-image': ImageModelCaps(
    maxReferences: 14,
    imageSizes: ['512', '1K', '2K', '4K'],
    aspectRatios: _wideAspectRatios,
  ),
  'gemini-3-pro-image': ImageModelCaps(
    maxReferences: 11,
    imageSizes: ['1K', '2K', '4K'],
    aspectRatios: [
      '1:1',
      '2:3',
      '3:2',
      '3:4',
      '4:3',
      '4:5',
      '5:4',
      '9:16',
      '16:9',
      '21:9',
    ],
  ),
  'gemini-2.5-flash-image': ImageModelCaps(
    maxReferences: 3,
    // The model rejects imageSize — never send it.
    imageSizes: null,
    aspectRatios: [
      '1:1',
      '2:3',
      '3:2',
      '3:4',
      '4:3',
      '4:5',
      '5:4',
      '9:16',
      '16:9',
      '21:9',
    ],
  ),
  'unknown': ImageModelCaps(
    maxReferences: maxGenerationReferenceImages,
    imageSizes: GeminiConstants.imageSizes,
    aspectRatios: GeminiConstants.aspectRatios,
  ),
};

ImageModelCaps geminiCapabilities(String? modelId) =>
    _geminiCaps[classifyGeminiImageModel(modelId)] ?? _geminiCaps['unknown']!;

/// rout.my serves Gemini image models through its Gemini-compatible
/// `/compatible/v1beta` route, not through `/images/edits`. They still take
/// inlineData references there.
bool isRoutmyGeminiModel(String? modelId) {
  final id = (modelId ?? '').toLowerCase();
  return id.contains('gemini') || id.contains('nano-banana');
}

// ───────────────────────── OpenAI-compatible ─────────────────────────

/// `gpt-image-1.5` | `gpt-image-1-mini` | `gpt-image-1` | `gpt-image`
/// | `flux-kontext` | `dall-e-3` | `dall-e-2` | `unknown`.
String classifyOpenAiImageModel(String? modelId) {
  final id = (modelId ?? '').toLowerCase().trim();
  if (id.contains('gpt-image-1.5') || id.contains('gpt-image-1-5')) {
    return 'gpt-image-1.5';
  }
  if (id.contains('gpt-image-1-mini')) return 'gpt-image-1-mini';
  if (id.contains('gpt-image-1')) return 'gpt-image-1';
  if (id.contains('gpt-image')) return 'gpt-image';
  if (id.contains('flux-1-kontext') || id.contains('flux-kontext')) {
    return 'flux-kontext';
  }
  if (id.contains('dall-e-3')) return 'dall-e-3';
  if (id.contains('dall-e-2')) return 'dall-e-2';
  return 'unknown';
}

/// The gpt-image family supports multi-image `/v1/images/edits` via `image[]`.
bool isGptImageFamily(String kind) =>
    kind == 'gpt-image-1.5' ||
    kind == 'gpt-image-1-mini' ||
    kind == 'gpt-image-1' ||
    kind == 'gpt-image';

/// References accepted by `/v1/images/edits` for a model family.
/// Unknown model ids belong to custom OpenAI-compatible proxies; keep the
/// reference UI available for them and let the proxy accept or reject the
/// edit request. dall-e-3 stays generation-only.
int openAiMaxReferences(String kind) {
  if (isGptImageFamily(kind)) return maxGenerationReferenceImages;
  if (kind == 'flux-kontext') return 1;
  if (kind == 'dall-e-2') return 1;
  if (kind == 'dall-e-3') return 0;
  return maxGenerationReferenceImages;
}

/// Maps an aspect ratio to the `size` string a model family understands.
/// Returns null when the family has no mapping — the caller falls back to the
/// configured size.
String? openAiAspectRatioToSize(String? aspect, String kind) {
  final value = (aspect ?? '').trim();
  if (value.isEmpty) return null;

  if (isGptImageFamily(kind)) {
    return const {
      '1:1': '1024x1024',
      '16:9': '1536x1024',
      '9:16': '1024x1536',
      '3:2': '1536x1024',
      '2:3': '1024x1536',
      '4:3': '1536x1024',
      '3:4': '1024x1536',
    }[value];
  }
  if (kind == 'dall-e-3') {
    return const {
      '1:1': '1024x1024',
      '16:9': '1792x1024',
      '9:16': '1024x1792',
    }[value];
  }
  if (kind == 'dall-e-2') return '1024x1024';
  return null;
}

/// The exact frame for an aspect ratio: sides divisible by 16, the long one
/// 1536.
const _exactSizes = {
  '1:1': '1024x1024',
  '2:3': '1024x1536',
  '3:2': '1536x1024',
  '3:4': '1152x1536',
  '4:3': '1536x1152',
  '9:16': '864x1536',
  '16:9': '1536x864',
};

/// The frames SDXL checkpoints were trained on, about one megapixel each. Their
/// sides divide by 64, so NovelAI models draw them too.
const _sdxlSizes = {
  '1:1': '1024x1024',
  '2:3': '832x1216',
  '3:2': '1216x832',
  '3:4': '896x1152',
  '4:3': '1152x896',
  '9:16': '768x1344',
  '16:9': '1344x768',
};

/// The one-megapixel frame of [ratio], or the closest there is, as `WxH`.
String megapixelSizeFor(String ratio) =>
    _sdxlSizes[const {'4:5': '3:4', '5:4': '4:3', '21:9': '16:9'}[ratio] ??
        ratio] ??
    _sdxlSizes['1:1']!;

/// The `size` to ask [model] for, and the one to fall back to when the service
/// refuses it. Only DALL·E and the first GPT image models are tied to a few
/// fixed sizes; the others draw the ratio they are asked for, and a proxy may
/// still know only the fixed ones. Null when the ratio has no size.
({String size, String? fallback})? imageSizeForAspect(
  String? aspect,
  String model,
) {
  final value = (aspect ?? '').trim();
  final kind = classifyOpenAiImageModel(model);
  if (kind != 'unknown' && kind != 'gpt-image' && kind != 'flux-kontext') {
    final size = openAiAspectRatioToSize(value, kind);
    return size == null ? null : (size: size, fallback: null);
  }
  final size = (isAnimeTagModel(model) ? _sdxlSizes : _exactSizes)[value];
  if (size == null) return null;
  final fixed = openAiAspectRatioToSize(value, 'gpt-image');
  return (size: size, fallback: fixed == size ? null : fixed);
}

/// Normalizes the UI quality value for a model family. Returns null when the
/// parameter is not supported and must be omitted.
String? normalizeOpenAiQuality(String? userQuality, String kind) {
  final q = (userQuality ?? '').toLowerCase().trim();

  if (isGptImageFamily(kind)) {
    if (const {'low', 'medium', 'high', 'auto'}.contains(q)) return q;
    if (q == 'hd') return 'high';
    if (q == 'standard') return 'medium';
    return 'auto';
  }
  if (kind == 'dall-e-3') {
    return const {'standard', 'hd'}.contains(q) ? q : 'standard';
  }
  if (kind == 'dall-e-2') return 'standard';
  return q.isEmpty ? null : q;
}

// ───────────────────────── OpenRouter ─────────────────────────

/// Gemini kinds are delegated to [geminiCapabilities]; everything else gets
/// generic capabilities (aspect ratio allowed, no image size).
String classifyOpenRouterImageModel(String? modelId) {
  final id = (modelId ?? '').toLowerCase().trim();
  if (id.isEmpty) return 'unknown';

  if (id.startsWith('google/')) {
    final kind = classifyGeminiImageModel(id.substring('google/'.length));
    if (kind != 'unknown') return kind;
  }
  if (id.startsWith('black-forest-labs/')) return 'flux';
  if (id.startsWith('sourceful/')) return 'sourceful';
  return 'unknown';
}

bool isGeminiOpenRouterModel(String? modelId) {
  final kind = classifyOpenRouterImageModel(modelId);
  return kind.startsWith('gemini-');
}

ImageModelCaps openRouterCapabilities(String? modelId) {
  final kind = classifyOpenRouterImageModel(modelId);
  if (kind.startsWith('gemini-')) return _geminiCaps[kind]!;
  return const ImageModelCaps(
    maxReferences: maxGenerationReferenceImages,
    imageSizes: null,
    aspectRatios: OpenRouterConstants.aspectRatios,
  );
}

// ───────────────────────── Active provider ─────────────────────────

/// Whether the picture is drawn by a NovelAI model — NovelAI itself, or a
/// service that resells it (Naistera, rout.my, an OpenAI-compatible proxy).
bool drawsWithNovelAI(ImageGenSettings settings) => switch (settings.apiType) {
  ImageGenApiType.novelai => true,
  ImageGenApiType.naistera => isNovelAIModelId(settings.naisteraModel),
  ImageGenApiType.routmy => isNovelAIModelId(settings.routmyModel),
  ImageGenApiType.openrouter => isNovelAIModelId(settings.openrouter.model),
  ImageGenApiType.electronhub => isNovelAIModelId(settings.electronhub.model),
  ImageGenApiType.openai => isNovelAIModelId(settings.customModel),
  _ => false,
};

/// Whether the active provider reads the prose Glaze writes about references:
/// who is on which picture and the "copy these appearances"
/// instruction. Chat-style image models need it to tell who is in which
/// picture. NovelAI takes its references natively (Precise Reference) and
/// reads the prompt as tags, so that text only gets drawn into the image.
/// Anime checkpoints read tags too.
bool providerReadsReferenceText(ImageGenSettings settings) =>
    !drawsWithNovelAI(settings) && !drawsWithAnimeTags(settings);

/// Whether the service takes a caption along with each reference picture. The
/// others get bare pictures, so the prompt has to say who is on which.
bool captionsReferences(ImageGenSettings settings) =>
    switch (settings.apiType) {
      ImageGenApiType.naistera ||
      ImageGenApiType.gemini ||
      ImageGenApiType.openrouter => true,
      ImageGenApiType.routmy => isRoutmyGeminiModel(settings.routmyModel),
      _ => false,
    };

/// Whether character appearance text goes into the prompt as bare lines
/// instead of a "Character descriptions:" block — for NovelAI, which would
/// draw the heading, and for anime checkpoints.
bool providerTakesPlainAppearanceText(ImageGenSettings settings) =>
    drawsWithNovelAI(settings) || drawsWithAnimeTags(settings);

/// A Stable Diffusion backend the user runs: it reads the prompt as tags.
bool isLocalDiffusion(ImageGenApiType type) =>
    type == ImageGenApiType.a1111 || type == ImageGenApiType.comfyui;

/// Anime checkpoints trained on Danbooru tags, by what their ids are called.
final _tagModel = RegExp(
  r'animagine|illustrious|noob-?ai|pony|wai-?nsfw|waifu-?diffusion|hassaku|kohaku',
  caseSensitive: false,
);

/// The id the active service knows the model by. Empty for a provider whose
/// model does not decide how the prompt is written.
String imageModelId(ImageGenSettings settings) => switch (settings.apiType) {
  ImageGenApiType.openai => settings.customModel,
  ImageGenApiType.naistera => settings.naisteraModel,
  ImageGenApiType.routmy => settings.routmyModel,
  ImageGenApiType.openrouter => settings.openrouter.model,
  ImageGenApiType.electronhub => settings.electronhub.model,
  ImageGenApiType.tensorart => settings.tensorart.toolName,
  _ => '',
};

/// Whether another service draws with an anime Stable Diffusion checkpoint.
bool drawsWithAnimeTags(ImageGenSettings settings) =>
    isAnimeTagModel(imageModelId(settings));

bool isAnimeTagModel(String? model) => _tagModel.hasMatch(model ?? '');

/// Whether the active model reads the prompt as tags (NovelAI, Stable
/// Diffusion) rather than as a description in words (GPT, Gemini, FLUX).
bool readsPromptAsTags(ImageGenSettings settings) =>
    drawsWithNovelAI(settings) ||
    isLocalDiffusion(settings.apiType) ||
    drawsWithAnimeTags(settings);

/// Whether the active model is told what to leave out by the prompt itself:
/// it reads words, and its service has no field for a negative prompt.
bool readsNegativeInPrompt(ImageGenSettings settings) =>
    !readsPromptAsTags(settings) &&
    !(settings.apiType == ImageGenApiType.naistera &&
        settings.naisteraSupportsNegativePrompt);

/// Whether NovelAI would take reference pictures but the user has not turned
/// them on ([NovelAIImageSettings.sendReferences]).
bool novelAiReferencesOff(ImageGenSettings settings) =>
    settings.apiType == ImageGenApiType.novelai &&
    !settings.novelai.sendReferences &&
    NovelAIConstants.supportsReferences(settings.novelai.model);

/// Translation key of the note shown where pictures are not sent.
String noPicturesNoteKey(ImageGenSettings settings) =>
    novelAiReferencesOff(settings)
    ? 'imggen_nai_send_refs_off_note'
    : 'imggen_person_no_pictures';

/// How many reference images the active provider/model accepts per request.
/// 0 — references are unsupported and the UI hides the reference sections.
int providerMaxReferences(ImageGenSettings settings) {
  // Anime checkpoints take no references on any provider: the images are not
  // what an avatar is sent for, and they read the prompt as tags.
  if (drawsWithAnimeTags(settings)) return 0;
  switch (settings.apiType) {
    case ImageGenApiType.openai:
      // Resold NovelAI models take no references over the images API: at most
      // they redraw the picture, which is not what an avatar is sent for.
      if (isNovelAIModelId(settings.customModel)) return 0;
      return openAiMaxReferences(
        classifyOpenAiImageModel(settings.customModel),
      );
    case ImageGenApiType.electronhub:
      return openAiMaxReferences(
        classifyOpenAiImageModel(settings.electronhub.model),
      );
    case ImageGenApiType.gemini:
      final model = settings.customModel.isEmpty
          ? GeminiConstants.defaultModel
          : settings.customModel;
      return geminiCapabilities(model).maxReferences;
    case ImageGenApiType.openrouter:
      return openRouterCapabilities(settings.openrouter.model).maxReferences;
    case ImageGenApiType.xai:
      // Unlike the upstream extension — which hides the reference UI for
      // generation-only models but still attaches references to the request —
      // an unsupported model reports 0 here, so nothing reaches /v1/images/edits.
      return XaiConstants.supportsReferences(settings.xai.model)
          ? XaiConstants.maxReferences
          : 0;
    case ImageGenApiType.naistera:
      return settings.naisteraSupportsReferences
          ? maxGenerationReferenceImages
          : 0;
    case ImageGenApiType.routmy:
      // Gemini models go through rout.my's Gemini-compatible route, which takes
      // inlineData references. Everything else only gets references when the
      // catalog advertises `/v1/images/edits`.
      if (isRoutmyGeminiModel(settings.routmyModel)) {
        return geminiCapabilities(settings.routmyModel).maxReferences;
      }
      // The catalog lists that route for NovelAI models as well, but there it
      // redraws the picture it is given.
      if (isNovelAIModelId(settings.routmyModel)) return 0;
      return settings.routmySupportsReferences
          ? routmyMaxInjectedReferenceImages
          : 0;
    case ImageGenApiType.a1111:
      // txt2img only.
      return 0;
    case ImageGenApiType.novelai:
      // Precise Reference (Director Tools) exists on V4.5 and V5.
      return settings.novelai.sendReferences &&
              NovelAIConstants.supportsReferences(settings.novelai.model)
          ? NovelAIConstants.maxReferences
          : 0;
    case ImageGenApiType.comfyui:
      // The workflow decides whether any image-loading node exists, so the
      // reference library is not offered.
      return 0;
    case ImageGenApiType.tensorart:
      return settings.tensorart.supportsReferences
          ? TensorArtConstants.maxReferences
          : 0;
  }
}
