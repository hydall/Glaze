/// Provider-specific constant tables for image generation.
///
/// Kept out of `image_gen_models.dart` (which re-exports this file) so the
/// freezed model stays readable while the provider catalog grows.
///
/// The OpenRouter / Electron Hub / AUTOMATIC1111 tables are ported from
/// https://github.com/0xl0cal/sillyimages (`src/providers.js`, `src/settings.js`).
library;

import 'dart:math';

import 'novelai_prompt.dart';

const routmyMaxInjectedReferenceImages = 10;

/// Upper bound on how many reference images any provider is asked to accept in
/// a single request. Providers narrow it further via their capability tables.
const maxGenerationReferenceImages = 10;

/// Pictures sent of one character or persona, the avatar included: more add
/// little to a likeness and leave no room for anyone else. Anyone from the
/// reference library gets one.
const maxPicturesPerPerson = 3;

/// Sentinel size value shown as the last entry of every size / resolution
/// picker. Picking it swaps the preset list for the manual width / height
/// fields; the request then carries `{width}x{height}`.
const customImageSizeOption = 'Custom';

/// Default critical instruction prefixed to a prompt whenever at least one
/// reference image is sent. Editable and switchable off in settings.
const defaultReferenceInstruction =
    '[CRITICAL: The reference image(s) above show the EXACT appearance of the '
    'character(s). You MUST precisely copy their: face structure, eye color, '
    'hair color and style, skin tone, body type, clothing, and all distinctive '
    'features. Do not deviate from the reference appearances.]';

/// Which rout.my host the single rout.my provider talks to. Both mirrors serve
/// the same API and catalog; the RU host is offered as an option, with the
/// global host as the default. There is no automatic selection.
enum RoutMyMirror {
  global,
  ru;

  String get label => switch (this) {
    RoutMyMirror.global => 'rout.my',
    RoutMyMirror.ru => 'RU-rout.my',
  };

  String get baseUrl => switch (this) {
    RoutMyMirror.global => RoutMyConstants.baseUrl,
    RoutMyMirror.ru => RoutMyConstants.ruBaseUrl,
  };
}

class RoutMyConstants {
  static const String baseUrl = 'https://api.rout.my';

  /// RU mirror of the same API. Both hosts serve the same catalog and accept
  /// the same keys; the mirror is selected manually in settings.
  static const String ruBaseUrl = 'https://ru-api.rout.my';

  /// Shipped shortlist, used until `GET /v1/models` has been loaded. The live
  /// catalog ([ImageGenSettings.routmyModels]) is the source of truth; this is
  /// only a fallback for the labels and for a fresh install.
  static const models = [
    ('google/gemini-3.1-flash-image-preview', 'Gemini 3.1 Flash Image'),
    ('google/gemini-3.1-flash-lite-image', 'Gemini 3.1 Flash Lite Image'),
    ('google/gemini-3-pro-image', 'Gemini 3 Pro Image'),
    ('google/gemini-omni-flash-preview', 'Gemini Omni Flash'),
    ('openai/gpt-image-1.5', 'GPT Image 1.5'),
    ('openai/gpt-image-2', 'GPT Image 2'),
    ('openai/gpt-image-2.5-flare', 'GPT Image 2.5 Flare'),
    ('openai/gpt-image-2.5-sunburst', 'GPT Image 2.5 Sunburst'),
    ('meta/muse-spark-1.1', 'Muse Spark 1.1'),
    ('bytedance/seedream-5.0-pro', 'Seedream 5.0 Pro'),
  ];

  /// Human-readable label for a model id — the shipped shortlist name when it
  /// is known, otherwise the raw id.
  static String labelFor(String id) {
    for (final (modelId, label) in models) {
      if (modelId == id) return label;
    }
    return id;
  }

  /// Reference images for the images API go through `/v1/images/edits`, and
  /// the live catalog advertises that endpoint only for the
  /// `openai/gpt-image-*` family. Gemini models are different: the dispatcher
  /// sends them through rout.my's Gemini-compatible route with inlineData
  /// references instead (see [isRoutmyGeminiModel]).
  static bool supportsReferences(String? model) =>
      (model ?? '').toLowerCase().contains('gpt-image');

  /// Models that take references through `/v1/images/edits` instead of the
  /// plain `/v1/images/generations` route.
  static bool isEditModel(String? model) => supportsReferences(model);

  static const aspectRatios = [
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
  ];

  static const imageSizes = ['1K', '2K', '4K'];
  static const seedreamImageSizes = ['1K', '2K'];
}

/// TensorArt / Tusi OpenAPI (`/openworks/v1`).
///
/// The API is task-based rather than model-based: `tool/list` describes the
/// available generation tools, `task` submits one, `task/query` polls it and
/// the finished files are downloaded from the returned URLs.
class TensorArtConstants {
  static const String defaultEndpoint =
      'https://openapi.tensor.art/openworks/v1';

  /// Host used by Tusi access keys (`ak_tusi...`).
  static const String tusiEndpoint = 'https://openapi.tusiart.cn/openworks/v1';

  static const String accessKeyUrl = 'https://tensor.art/settings/access-key';

  /// Cheap anime text-to-image tool available in the shipped catalog.
  static const String defaultTool = 'anime_lab_wai_illustrious';

  static const aspectRatios = [
    'auto',
    '21:9',
    '16:9',
    '4:3',
    '3:2',
    '1:1',
    '9:16',
    '3:4',
    '2:3',
    '5:4',
    '4:5',
  ];

  static const imageSizes = ['1K', '2K', '4K'];

  static const int maxReferences = 10;

  /// Resolves the API base: an explicit endpoint wins, otherwise the key
  /// prefix selects the TensorArt or Tusi host. A bare host gets the
  /// `/openworks/v1` suffix so users can paste either form.
  static String resolveEndpoint(String endpoint, String accessKey) {
    var base = endpoint.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      base = accessKey.trim().startsWith('ak_tusi')
          ? tusiEndpoint
          : defaultEndpoint;
    }
    if (base.endsWith('/openworks')) {
      base = '$base/v1';
    } else if (!base.contains('/openworks')) {
      base = '$base/openworks/v1';
    }
    return base;
  }
}

class NaisteraConstants {
  /// Base of the public API. The generation route is `/api/generate`; the
  /// legacy `/prompt/api/img` route answers 405 Method Not Allowed.
  static const String baseUrl = 'https://naistera.org';

  static const String defaultModel = 'nano-banana-2';

  static const models = [
    ('nano-banana-2', 'Nano Banana 2'),
    ('nano-banana-2-lite', 'Nano Banana 2 Lite'),
    ('novelai-v4.5', 'NovelAI V4.5'),
    ('novelai-v5', 'NovelAI V5'),
  ];

  static const aspectRatios = ['1:1', '16:9', '9:16', '3:2', '2:3'];

  /// Longest `negative_prompt` the API takes; a longer one is a 422.
  static const int maxNegativePromptLength = 4000;

  /// Maps stored and retired model labels onto the ids the API accepts today,
  /// so a settings blob written by an older build keeps generating.
  ///
  /// `grok` / `grok-pro` are deprecated and hidden from the catalog, so they
  /// fold into [defaultModel]. An id that is not a known alias passes through
  /// untouched: since the catalog is loaded from `GET /api/models`, anything
  /// the API adds later must survive this, and rewriting it would silently
  /// generate with the wrong model.
  static String normalizeModel(String? model) {
    final trimmed = (model ?? '').trim();
    if (trimmed.isEmpty) return defaultModel;
    switch (trimmed.toLowerCase()) {
      case 'grok':
      case 'grok pro':
      case 'grok-pro':
      case 'grok-imagine-pro':
      case 'imagine-pro':
      case 'nano-banana':
      case 'nano banana':
      case 'nano banana pro':
      case 'nano-banana-pro':
      case 'nano-banana-2':
      case 'nano banana 2':
        return defaultModel;
      case 'novel ai':
      case 'novelai':
        return 'novelai';
    }
    // Case is preserved — a catalog id may well be case-sensitive.
    return trimmed;
  }

  /// Fallback until the catalog is loaded: NovelAI models are text-only.
  static bool supportsReferences(String? model) =>
      !isNovelAIModel(normalizeModel(model));

  /// Fallback until the catalog is loaded: only NovelAI models take a
  /// `negative_prompt`.
  static bool supportsNegativePrompt(String? model) =>
      isNovelAIModel(normalizeModel(model));

  /// The NovelAI model behind a Naistera id, whose quality tags and
  /// undesired-content presets apply.
  static String novelAIModelFor(String? model) =>
      normalizeModel(model).contains('4.5')
      ? 'nai-diffusion-4-5-full'
      : 'nai-diffusion-5-full';

  static final _sceneEnd = RegExp(
    r'\\?\||\btext\s*:',
    caseSensitive: false,
  );

  /// Adds NovelAI's quality tags to the scene, ahead of the character lines
  /// (`\| ...`) and of a `Text:` line: NovelAI draws whatever follows that one.
  /// `no text` stays out when the prompt asks for text.
  static String withQualityTags(String prompt, String? model) => addSceneTags(
    prompt,
    NovelAIConstants.qualityTagsFor(novelAIModelFor(model)),
  );

  /// [lettering] says the picture has written words even though [prompt] has no
  /// `Text:` line of its own; `no text` would fight them.
  static String addSceneTags(
    String prompt,
    String qualityTags, {
    bool lettering = false,
  }) {
    var tags = qualityTags;
    if (lettering ||
        RegExp(r'\btext\s*:', caseSensitive: false).hasMatch(prompt)) {
      tags = tags.split(', ').where((tag) => tag != 'no text').join(', ');
    }
    final end = _sceneEnd.firstMatch(prompt)?.start ?? prompt.length;
    final scene = prompt
        .substring(0, end)
        .trim()
        .replaceFirst(RegExp(r'[\s,]+$'), '');
    final rest = prompt.substring(end).trim();
    return [
      if (scene.isEmpty) tags else '$scene, $tags',
      if (rest.isNotEmpty) rest,
    ].join('\n');
  }

  /// NovelAI models take the style as a plain prefix — the `[STYLE: ...]`
  /// wrapper reaches the sampler as literal tokens and poisons the image.
  static bool isNovelAIModel(String? model) => RegExp(
    r'^novelai(-|$)',
    caseSensitive: false,
  ).hasMatch((model ?? '').trim());
}

/// xAI Imagine (`https://api.x.ai`).
///
/// Ported from https://github.com/0xl0cal/sillyimages (`XAIProvider`):
/// `/v1/images/generations` without references, `/v1/images/edits` with them,
/// and a `quality` parameter only `grok-imagine-image-2.0` understands.
class XaiConstants {
  static const String defaultEndpoint = 'https://api.x.ai';

  /// Reference images accepted by one `/v1/images/edits` request.
  static const int maxReferences = 3;

  static const models = [
    ('grok-imagine-image-2.0', 'Grok Imagine Image 2.0'),
    ('grok-imagine-image', 'Grok Imagine Image'),
    ('grok-2-image', 'Grok 2 Image'),
  ];

  static const aspectRatios = [
    'auto',
    '1:1',
    '16:9',
    '9:16',
    '4:3',
    '3:4',
    '3:2',
    '2:3',
    '2:1',
    '1:2',
    '19.5:9',
    '9:19.5',
    '20:9',
    '9:20',
  ];

  static const resolutions = ['1k', '2k'];
  static const qualities = ['low', 'medium'];

  /// Only the Imagine image models round-trip reference images; `grok-2-image`
  /// is generation-only and 400s on `/v1/images/edits`.
  ///
  /// The upstream extension checks this too, but only to show or hide the
  /// reference rows — its collector still attaches references for every xAI
  /// model. Here the same predicate also drives [providerMaxReferences], so a
  /// generation-only model never reaches `/edits`.
  static bool supportsReferences(String? model) =>
      (model ?? '').toLowerCase().contains('grok-imagine-image');

  /// `quality` is rejected by every Imagine model except 2.0.
  static bool supportsQuality(String? model) =>
      (model ?? '').toLowerCase().contains('grok-imagine-image-2.0');

  static String normalizeAspectRatio(String? value) {
    final normalized = (value ?? '').trim();
    return aspectRatios.contains(normalized) ? normalized : '1:1';
  }

  static String normalizeResolution(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    // A manual `{width}x{height}` resolution is passed through untouched.
    if (normalized.contains('x')) return normalized;
    return normalized == '2k' ? '2k' : '1k';
  }

  static String normalizeQuality(String? value) =>
      (value ?? '').trim().toLowerCase() == 'low' ? 'low' : 'medium';

  /// Strips a trailing `/v1` so the client can append its own paths.
  static String normalizeEndpoint(String? endpoint) {
    final trimmed = (endpoint ?? '').trim().replaceFirst(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return defaultEndpoint;
    return trimmed.replaceFirst(RegExp(r'/v1$', caseSensitive: false), '');
  }
}

class OpenAIConstants {
  static const String defaultEndpoint = 'https://api.openai.com/v1';

  static const sizes = ['1024x1024', '1792x1024', '1024x1792', '512x512'];
  static const qualities = ['standard', 'hd'];

  /// Aspect ratios offered in the UI; mapped to a concrete `size` per model
  /// family by [openAiAspectRatioToSize].
  static const aspectRatios = [
    '1:1',
    '16:9',
    '9:16',
    '3:2',
    '2:3',
    '4:3',
    '3:4',
  ];
}

class GeminiConstants {
  /// Drawn with while no model is chosen. Imagen is no longer served.
  static const defaultModel = 'gemini-nano-banana-2.1';

  static const String defaultEndpoint =
      'https://generativelanguage.googleapis.com';

  static const aspectRatios = [
    '1:1',
    '9:16',
    '16:9',
    '3:4',
    '4:3',
    '2:3',
    '3:2',
  ];
  static const imageSizes = ['1K', '2K', '4K'];
}

class OpenRouterConstants {
  static const String defaultEndpoint = 'https://openrouter.ai/api/v1';

  /// Shortlist shown in the model picker. Any other id can be typed in.
  static const models = [
    ('google/gemini-3.1-flash-image-preview', 'Gemini 3.1 Flash Image'),
    ('google/gemini-3-pro-image-preview', 'Gemini 3 Pro Image'),
    ('google/gemini-2.5-flash-image', 'Gemini 2.5 Flash Image'),
    ('black-forest-labs/flux-1.1-pro', 'FLUX 1.1 Pro'),
    ('black-forest-labs/flux-kontext-max', 'FLUX Kontext Max'),
  ];

  /// Presets OpenRouter maps to concrete sizes on their side. The extra
  /// 1:4 / 4:1 / 1:8 / 8:1 ratios are Gemini 3.1 Flash only.
  static const aspectRatios = [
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
  ];

  static const imageSizes = ['1K', '2K', '4K'];
}

class ElectronHubConstants {
  static const String defaultEndpoint = 'https://api.electronhub.ai';

  static const models = [
    ('gpt-image-1.5', 'GPT Image 1.5'),
    ('gpt-image-1', 'GPT Image 1'),
    ('gpt-image-1-mini', 'GPT Image 1 Mini'),
    ('flux-1-kontext-pro', 'FLUX.1 Kontext Pro'),
    ('flux-1-kontext-max', 'FLUX.1 Kontext Max'),
    ('dall-e-3', 'DALL·E 3'),
  ];

  static const sizes = OpenAIConstants.sizes;
  static const qualities = OpenAIConstants.qualities;
  static const aspectRatios = OpenAIConstants.aspectRatios;
}

/// NovelAI Image Generation (`POST {image base}/ai/generate-image`).
///
/// The image endpoints moved off `api.novelai.net`; the current base is
/// `https://image.novelai.net`, documented at
/// https://image.novelai.net/docs/index.html (spec at `docs/doc.json`).
/// Authentication is the NovelAI persistent token sent as `Authorization:
/// Bearer`. The response is a ZIP attachment holding the generated image(s)
/// (or JSON when `Accept: application/json` is sent). Every table below — model
/// ids, samplers, quality tags, undesired-content presets — mirrors the live
/// NovelAI web client, not a third-party wrapper.
class NovelAIConstants {
  static const String defaultEndpoint = 'https://image.novelai.net';

  static const String defaultModel = 'nai-diffusion-4-5-full';

  static const models = [
    ('nai-diffusion-5-full', 'NovelAI Diffusion V5 Full'),
    ('nai-diffusion-5-curated', 'NovelAI Diffusion V5 Curated'),
    ('nai-diffusion-4-5-full', 'NovelAI Diffusion V4.5 Full'),
    ('nai-diffusion-4-5-curated', 'NovelAI Diffusion V4.5 Curated'),
    ('nai-diffusion-4-full', 'NovelAI Diffusion V4 Full'),
    ('nai-diffusion-4-curated-preview', 'NovelAI Diffusion V4 Curated'),
    ('nai-diffusion-3', 'NovelAI Diffusion Anime V3'),
    ('nai-diffusion-furry-3', 'NovelAI Diffusion Furry V3'),
  ];

  static const samplers = [
    ('k_euler', 'Euler'),
    ('k_euler_ancestral', 'Euler Ancestral'),
    ('k_dpm_2', 'DPM2'),
    ('k_dpm_2_ancestral', 'DPM2 Ancestral'),
    ('k_dpmpp_2m', 'DPM++ 2M'),
    ('k_dpmpp_2s_ancestral', 'DPM++ 2S Ancestral'),
    ('k_dpmpp_sde', 'DPM++ SDE'),
    ('ddim', 'DDIM'),
  ];

  static const noiseSchedules = ['karras', 'exponential', 'polyexponential'];

  /// (label, width, height)
  static const resolutionPresets = [
    ('Portrait · 832x1216', 832, 1216),
    ('Landscape · 1216x832', 1216, 832),
    ('Square · 1024x1024', 1024, 1024),
    ('Large portrait · 1024x1536', 1024, 1536),
    ('Large landscape · 1536x1024', 1536, 1024),
  ];

  /// The "Custom" entry appended to [resolutionPresets] in the picker. Its
  /// zero size marks it as the manual width / height choice.
  static const customResolutionPreset = ('Custom', 0, 0);

  /// (id, label, wire index). The wire `ucPreset` is 0-3; the preset text is
  /// merged into `negative_prompt` by the client, matching the web UI. `none`
  /// is a UI-only choice: it sends index 0 but no preset text.
  static const ucPresets = [
    ('heavy', 'Heavy', 0),
    ('light', 'Light', 1),
    ('furry_focus', 'Furry Focus', 2),
    ('human_focus', 'Human Focus', 3),
  ];

  /// UI id for "no undesired-content preset".
  static const ucPresetNone = 'none';

  /// Quality-tag suffix appended to the positive prompt by `qualityToggle`.
  /// These are the exact strings the live web app's model table carries.
  static const _qualityTags = <String, String>{
    'nai-diffusion-5-full': 'very aesthetic, masterpiece, no text',
    'nai-diffusion-5-curated': 'very aesthetic, masterpiece, no text',
    'nai-diffusion-4-5-full': 'very aesthetic, masterpiece, no text',
    'nai-diffusion-4-5-curated':
        'very aesthetic, masterpiece, no text, -0.8::feet::, rating:general',
    'nai-diffusion-4-full': 'no text, best quality, very aesthetic, absurdres',
    'nai-diffusion-4-curated-preview':
        'rating:general, best quality, very aesthetic, absurdres',
    'nai-diffusion-3': 'best quality, amazing quality, very aesthetic, absurdres',
    'nai-diffusion-furry-3': '{best quality}, {amazing quality}',
  };

  /// Quality tags for the selected model; unknown ids get the V5 standard set.
  static String qualityTagsFor(String? model) =>
      _qualityTags[normalizeModel(model)] ??
      'very aesthetic, masterpiece, no text';

  /// Adds the quality tags to the end of the scene, comma-separated — the web
  /// UI's "Add Quality Tags" behaviour. A prompt with a `Text:` line keeps that
  /// line last and goes without `no text`, which would fight it.
  static String applyQualityTags(String prompt, String? model) {
    var tags = qualityTagsFor(model);
    if (hasDrawnText(prompt)) {
      tags = tags.split(', ').where((tag) => tag != 'no text').join(', ');
    }
    return addNovelAITags(prompt, tags);
  }

  // Undesired-content preset text, per model — the exact strings the live web
  // app's preset table carries (they match https://docs.novelai.net/image/
  // undesiredcontent). The automatic `nsfw` guard is added by
  // [resolveNegativePrompt], not baked in here.
  static const Map<String, String> _ucV5 = {
    'heavy':
        'lowres, artistic error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'dithering, halftone, screentone, multiple views, logo, too many '
        'watermarks, negative space, blank page',
    'light':
        'lowres, bad hands, bad anatomy, artistic error, sepia, white haze, '
        'worst quality, very displeasing, jpeg artifacts, 0::ai-generated::',
    'furry_focus':
        '{worst quality}, distracting watermark, unfinished, bad quality, '
        '{widescreen}, upscale, {sequence}, {{grandfathered content}}, blurred '
        'foreground, chromatic aberration, sketch, everyone, [sketch '
        'background], simple, [flat colors], ych (character), outline, multiple '
        'scenes, [[horror (theme)]], comic',
    'human_focus':
        'lowres, artistic error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'dithering, halftone, screentone, multiple views, logo, too many '
        'watermarks, negative space, blank page, @_@, mismatched pupils, '
        'glowing eyes, bad anatomy',
  };

  static const Map<String, String> _ucV45Full = {
    'heavy':
        'lowres, artistic error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'dithering, halftone, screentone, multiple views, logo, too many '
        'watermarks, negative space, blank page',
    'light':
        'lowres, artistic error, scan artifacts, worst quality, bad quality, '
        'jpeg artifacts, multiple views, very displeasing, too many watermarks, '
        'negative space, blank page',
    'furry_focus':
        '{worst quality}, distracting watermark, unfinished, bad quality, '
        '{widescreen}, upscale, {sequence}, {{grandfathered content}}, blurred '
        'foreground, chromatic aberration, sketch, everyone, [sketch '
        'background], simple, [flat colors], ych (character), outline, multiple '
        'scenes, [[horror (theme)]], comic',
    'human_focus':
        'lowres, artistic error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'dithering, halftone, screentone, multiple views, logo, too many '
        'watermarks, negative space, blank page, @_@, mismatched pupils, '
        'glowing eyes, bad anatomy',
  };

  static const Map<String, String> _ucV45Curated = {
    'heavy':
        'blurry, lowres, upscaled, artistic error, film grain, scan artifacts, '
        'worst quality, bad quality, jpeg artifacts, very displeasing, '
        'chromatic aberration, halftone, multiple views, logo, too many '
        'watermarks, negative space, blank page',
    'light':
        'blurry, lowres, upscaled, artistic error, scan artifacts, jpeg '
        'artifacts, logo, too many watermarks, negative space, blank page',
    'human_focus':
        'blurry, lowres, upscaled, artistic error, film grain, scan artifacts, '
        'bad anatomy, bad hands, worst quality, bad quality, jpeg artifacts, '
        'very displeasing, chromatic aberration, halftone, multiple views, '
        'logo, too many watermarks, @_@, mismatched pupils, glowing eyes, '
        'negative space, blank page',
  };

  static const Map<String, String> _ucV4Full = {
    'heavy':
        'blurry, lowres, error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'multiple views, logo, too many watermarks, white blank page, blank page',
    'light':
        'blurry, lowres, error, worst quality, bad quality, jpeg artifacts, '
        'very displeasing, white blank page, blank page',
  };

  static const Map<String, String> _ucV4Curated = {
    'heavy':
        'blurry, lowres, error, film grain, scan artifacts, worst quality, '
        'bad quality, jpeg artifacts, very displeasing, chromatic aberration, '
        'logo, dated, signature, multiple views, gigantic breasts, white blank '
        'page, blank page',
    'light':
        'blurry, lowres, error, worst quality, bad quality, jpeg artifacts, '
        'very displeasing, logo, dated, signature, white blank page, blank page',
  };

  static const Map<String, String> _ucV3 = {
    'heavy':
        'lowres, {bad}, error, fewer, extra, missing, worst quality, jpeg '
        'artifacts, bad quality, watermark, unfinished, displeasing, chromatic '
        'aberration, signature, extra digits, artistic error, username, scan, '
        '[abstract]',
    'light':
        'lowres, jpeg artifacts, worst quality, watermark, blurry, very '
        'displeasing',
    'human_focus':
        'lowres, {bad}, error, fewer, extra, missing, worst quality, jpeg '
        'artifacts, bad quality, watermark, unfinished, displeasing, chromatic '
        'aberration, signature, extra digits, artistic error, username, scan, '
        '[abstract], bad anatomy, bad hands, @_@, mismatched pupils, '
        'heart-shaped pupils, glowing eyes',
  };

  static const Map<String, String> _ucFurryV3 = {
    'heavy':
        '{{worst quality}}, [displeasing], {unusual pupils}, guide lines, '
        '{{unfinished}}, {bad}, url, artist name, {{tall image}}, mosaic, '
        '{sketch page}, comic panel, impact (font), [dated], {logo}, ych, '
        '{what}, {where is your god now}, {distorted text}, repeated text, '
        '{floating head}, {1994}, {widescreen}, absolutely everyone, sequence, '
        '{compression artifacts}, hard translated, {cropped}, {commissioner '
        'name}, unknown text, high contrast',
    'light':
        '{worst quality}, guide lines, unfinished, bad, url, tall image, '
        'widescreen, compression artifacts, unknown text',
  };

  static const _ucPresetText = <String, Map<String, String>>{
    'nai-diffusion-5-full': _ucV5,
    'nai-diffusion-5-curated': _ucV5,
    'nai-diffusion-4-5-full': _ucV45Full,
    'nai-diffusion-4-5-curated': _ucV45Curated,
    'nai-diffusion-4-full': _ucV4Full,
    'nai-diffusion-4-curated-preview': _ucV4Curated,
    'nai-diffusion-3': _ucV3,
    'nai-diffusion-furry-3': _ucFurryV3,
  };

  /// Preset text for a model and UI preset id, or an empty string when the
  /// model has no such preset (or `none` is selected).
  static String ucPresetText(String? model, String? id) {
    final key = (id ?? '').trim();
    if (key.isEmpty || key == ucPresetNone) return '';
    return _ucPresetText[normalizeModel(model)]?[key] ?? '';
  }

  /// The final negative prompt, following the web UI: the selected preset is
  /// prepended to the user's own text, and non-curated models also get an
  /// `nsfw, ` guard unless the user already wrote it.
  static String resolveNegativePrompt({
    required String? model,
    required String presetId,
    required String userNegative,
  }) {
    final preset = ucPresetText(model, presetId);
    final user = userNegative.trim();
    var result = preset;
    if (user.isNotEmpty) {
      result = preset.isEmpty ? user : '$preset, $user';
    }
    if (preset.isNotEmpty &&
        !_skipsNsfwGuard(model) &&
        !user.toLowerCase().contains('nsfw')) {
      result = 'nsfw, $result';
    }
    return result;
  }

  /// Curated (and safe/custom) models never receive the automatic `nsfw` guard.
  static bool _skipsNsfwGuard(String? model) =>
      normalizeModel(model).toLowerCase().contains('curated');

  /// Character prompts [model] takes next to the scene.
  static int maxCharacters(String? model) =>
      isV5(normalizeModel(model)) ? 22 : 6;

  /// Precise Reference (Director Tools) images accepted per request, as on
  /// NovelAI's site.
  static const int maxReferences = 16;

  /// Anlas every Precise Reference adds to each image, on every plan.
  static const int referenceAnlas = 5;

  /// Opus generates without Anlas within all of these: an area of at most
  /// 1024x1024, 28 steps or fewer, one image per request (Glaze always asks
  /// for one).
  static const int freeMaxPixels = 1024 * 1024;
  static const int freeMaxSteps = 28;

  /// Precise Reference types, sent as the reference's `base_caption`
  /// (https://docs.novelai.net/en/image/precisereference/). Outfit
  /// (`costume`) exists on V5 only.
  ///
  /// V4.5 and V5 take references differently, as NovelAI's site sends them
  /// (ported from https://github.com/Guppy779/NovelAI-Krita-plugin):
  ///
  /// |                   | V4.5                     | V5                         |
  /// |-------------------|--------------------------|----------------------------|
  /// | types             | the three below          | also Outfit, plus "Prefer  |
  /// |                   |                          | same outfit"               |
  /// | Strength          | up to 1                  | up to 5                    |
  /// | Fidelity          | yes                      | no                         |
  /// | the picture       | fitted on black into one | cut to one of 97 sizes,    |
  /// |                   | of three sizes           | transparency kept          |
  static const referenceTypeCharacter = 'character';
  static const referenceTypeStyle = 'style';
  static const referenceTypeCharacterStyle = 'character&style';
  static const referenceTypeOutfit = 'costume';

  /// (id, translation key) of every reference type, in NovelAI's UI order.
  static const referenceTypes = [
    (referenceTypeCharacterStyle, 'imggen_nai_ref_type_character_style'),
    (referenceTypeCharacter, 'imggen_nai_ref_type_character'),
    (referenceTypeStyle, 'imggen_nai_ref_type_style'),
    (referenceTypeOutfit, 'imggen_nai_ref_type_outfit'),
  ];

  /// The reference types [model] offers.
  static List<(String, String)> referenceTypesFor(String? model) => [
    for (final type in referenceTypes)
      if (type.$1 != referenceTypeOutfit || referenceSupportsOutfit(model))
        type,
  ];

  /// [type] when it is a known reference type, otherwise [fallback].
  static String normalizeReferenceType(
    String? type, {
    String fallback = referenceTypeCharacterStyle,
  }) {
    for (final (id, _) in referenceTypes) {
      if (id == type) return id;
    }
    return fallback;
  }

  /// [type] when [model] offers it, otherwise [fallback] — an Outfit choice
  /// saved on V5 does not exist on V4.5.
  static String effectiveReferenceType(
    String? model,
    String? type, {
    String fallback = referenceTypeCharacterStyle,
  }) {
    for (final (id, _) in referenceTypesFor(model)) {
      if (id == type) return id;
    }
    return fallback;
  }

  /// The `base_caption` sent for a reference [type] on [model].
  ///
  /// V5 adds "Prefer same outfit": with it on, Character goes as
  /// `character_mainoutfit`; with it off, Character & Style goes as
  /// `character&style_anyoutfit`. V4.5 knows only the plain captions.
  static String referenceCaption({
    required String? model,
    required String type,
    required bool sameOutfit,
  }) {
    if (!referenceSupportsOutfit(model)) return type;
    return switch (type) {
      referenceTypeCharacter =>
        sameOutfit ? 'character_mainoutfit' : referenceTypeCharacter,
      referenceTypeCharacterStyle =>
        sameOutfit ? referenceTypeCharacterStyle : 'character&style_anyoutfit',
      _ => type,
    };
  }

  /// Whether "Prefer same outfit" applies to [type] on [model].
  static bool referenceHasOutfitChoice(String? model, String type) =>
      referenceSupportsOutfit(model) &&
      (type == referenceTypeCharacter || type == referenceTypeCharacterStyle);

  /// Lower bound of Strength and Fidelity. NovelAI's sliders start at 0, but
  /// its number field takes values below it to steer away from a reference.
  static const double referenceValueMin = -1;

  /// Upper bound of Strength: 1 on V4.5, 5 on V5.
  static double referenceStrengthMax(String? model) => isV5(model) ? 5 : 1;

  /// Upper bound of Fidelity.
  static const double referenceFidelityMax = 1;

  /// The three sizes a V4.5 reference is fitted into, on black. Any other size
  /// is rejected with a 400.
  static const referenceCanvases = [(1024, 1536), (1536, 1024), (1472, 1472)];

  /// The V4.5 canvas closest to [width]x[height] in aspect ratio, as
  /// NovelAI's site picks it.
  static (int, int) referenceCanvas(int width, int height) {
    final ratio = width / height;
    var best = referenceCanvases.first;
    for (final canvas in referenceCanvases) {
      if ((canvas.$1 / canvas.$2 - ratio).abs() <
          (best.$1 / best.$2 - ratio).abs()) {
        best = canvas;
      }
    }
    return best;
  }

  /// The 97 sizes a V5 reference is cut to: about a megapixel each, sides in
  /// multiples of 64, from 256x4096 through 1024x1024 to 4096x256.
  static final List<(int, int)> referenceCutSizes = () {
    final tall = [
      for (var height = 4096; height >= 1024; height -= 64)
        (1024 * 1024 ~/ height ~/ 64 * 64, height),
    ];
    return [
      ...tall,
      for (final (width, height) in tall.reversed.skip(1)) (height, width),
    ];
  }();

  /// The V5 size closest to [width]x[height] in shape (log aspect ratio).
  static (int, int) referenceCutSize(int width, int height) {
    double shape(int w, int h) => log(w / h);
    final target = shape(width, height);
    var best = referenceCutSizes.first;
    for (final size in referenceCutSizes) {
      if ((target - shape(size.$1, size.$2)).abs() <
          (target - shape(best.$1, best.$2)).abs()) {
        best = size;
      }
    }
    return best;
  }

  /// Maps a per-tag aspect ratio onto a preset resolution, or null when the
  /// ratio has no equivalent — the configured resolution is then used.
  static (int, int)? sizeForAspect(String? aspect) {
    switch ((aspect ?? '').trim()) {
      case '1:1':
        return (1024, 1024);
      case '3:4':
      case '2:3':
      case '9:16':
      case '1:2':
      case '10:24':
        return (832, 1216);
      case '4:3':
      case '3:2':
      case '16:9':
      case '2:1':
      case '24:10':
        return (1216, 832);
      default:
        return null;
    }
  }

  static String normalizeModel(String? model) {
    final trimmed = (model ?? '').trim();
    return trimmed.isEmpty ? defaultModel : trimmed;
  }

  /// [size] (`WIDTHxHEIGHT`) when it is no larger than a megapixel, the limit
  /// of the services that resell NovelAI; otherwise the preset of that shape.
  static (int, int) sizeWithinLimit(String size) {
    final match = RegExp(r'^\s*(\d+)x(\d+)\s*$').firstMatch(size);
    if (match == null) return (832, 1216);
    final (width, height) = (
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
    );
    if (width * height <= freeMaxPixels) return (width, height);
    if (width == height) return (1024, 1024);
    return width > height ? (1216, 832) : (832, 1216);
  }

  static String normalizeEndpoint(String? endpoint) {
    final trimmed = (endpoint ?? '').trim().replaceFirst(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? defaultEndpoint : trimmed;
  }

  static bool isOfficialEndpoint(String? endpoint) {
    final host = Uri.tryParse(normalizeEndpoint(endpoint))?.host ?? '';
    return host == 'novelai.net' || host.endsWith('.novelai.net');
  }

  /// V4 / V4.5 / V5 models take the structured `v4_prompt` instead of a plain
  /// `prompt` field.
  static bool isV4(String? model) {
    final id = normalizeModel(model).toLowerCase();
    return id.contains('nai-diffusion-4') || id.contains('nai-diffusion-5');
  }

  static bool isV5(String? model) =>
      normalizeModel(model).toLowerCase().contains('nai-diffusion-5');

  /// Precise Reference (Director Tools) exists on V4.5 and V5.
  static bool supportsReferences(String? model) {
    final id = normalizeModel(model).toLowerCase();
    return id.contains('nai-diffusion-4-5') || id.contains('nai-diffusion-5');
  }

  /// V5 cuts references to [referenceCutSizes] instead of fitting them into
  /// V4.5's three canvases.
  static bool referenceIsCut(String? model) => isV5(model);

  /// Fidelity exists on V4.5 only.
  static bool referenceSupportsFidelity(String? model) =>
      supportsReferences(model) && !isV5(model);

  /// Outfit references and "Prefer same outfit" are V5 only.
  static bool referenceSupportsOutfit(String? model) =>
      supportsReferences(model) && isV5(model);

  /// Integer sent as `ucPreset`; unknown ids fall back to `light`.
  static int ucPresetIndex(String? id) {
    final key = (id ?? '').trim();
    for (final (presetId, _, index) in ucPresets) {
      if (presetId == key) return index;
    }
    // `none` and unknown ids send 0, the value the web UI uses when no preset
    // is chosen. The actual text is driven by the merged negative prompt.
    return 0;
  }
}

/// AUTOMATIC1111 / Forge / reForge (`/sdapi/v1/txt2img`).
class A1111Constants {
  static const String defaultEndpoint = 'http://127.0.0.1:7860';

  static const samplers = [
    'Euler a',
    'Euler',
    'LMS',
    'Heun',
    'DPM2',
    'DPM2 a',
    'DPM++ 2S a',
    'DPM++ 2M',
    'DPM++ SDE',
    'DPM++ 2M SDE',
    'DDIM',
    'PLMS',
    'UniPC',
    'LCM',
    'Restart',
  ];

  static const schedulers = [
    'Automatic',
    'Karras',
    'Exponential',
    'SGM Uniform',
    'Simple',
    'Normal',
    'DDIM',
    'Beta',
  ];

  /// (id, width, height, label)
  static const resolutionPresets = [
    ('512x512', 512, 512, '512x512 (1:1, SD 1.5)'),
    ('768x512', 768, 512, '768x512 (3:2, SD 1.5)'),
    ('512x768', 512, 768, '512x768 (2:3, SD 1.5)'),
    ('960x540', 960, 540, '960x540 (16:9)'),
    ('540x960', 540, 960, '540x960 (9:16)'),
    ('1024x1024', 1024, 1024, '1024x1024 (1:1, SDXL)'),
    ('1152x896', 1152, 896, '1152x896 (9:7, SDXL)'),
    ('896x1152', 896, 1152, '896x1152 (7:9, SDXL)'),
    ('1216x832', 1216, 832, '1216x832 (19:13, SDXL)'),
    ('832x1216', 832, 1216, '832x1216 (13:19, SDXL)'),
    ('1344x768', 1344, 768, '1344x768 (4:3, SDXL)'),
    ('768x1344', 768, 1344, '768x1344 (3:4, SDXL)'),
    ('1536x640', 1536, 640, '1536x640 (24:10, SDXL)'),
    ('640x1536', 640, 1536, '640x1536 (10:24, SDXL)'),
    ('1920x1088', 1920, 1088, '1920x1088 (16:9, 1080p)'),
    ('1088x1920', 1088, 1920, '1088x1920 (9:16, 1080p)'),
  ];

  /// The "Custom" entry appended to [resolutionPresets] in the picker. Its
  /// zero size marks it as the manual width / height choice.
  static const customResolutionPreset = ('Custom', 0, 0, 'Custom');
}

/// ComfyUI (`/prompt` → `/history/{id}` → `/view`).
///
/// Ported from SillyTavern's stable-diffusion extension
/// (`public/scripts/extensions/stable-diffusion/index.js`,
/// `src/endpoints/stable-diffusion.js` and `default/content/Default_Comfy_Workflow.json`).
///
/// ComfyUI has no fixed request shape: the user supplies an API-format workflow
/// whose string tokens (`%prompt%`, `%steps%`, `%scale%`, …) are substituted per
/// request. The shipped [defaultWorkflow] is SillyTavern's default text-to-image
/// graph, so the settings work out of the box against a stock ComfyUI install.
class ComfyUiConstants {
  static const String defaultEndpoint = 'http://127.0.0.1:8188';

  /// SillyTavern's `defaultNegative` — used as the negative-prompt hint.
  static const String defaultNegativePrompt =
      'lowres, bad anatomy, bad hands, text, error, cropped, worst quality, '
      'low quality, normal quality, jpeg artifacts, signature, watermark, '
      'username, blurry';

  static const String defaultSampler = 'DDIM';
  static const String defaultScheduler = 'normal';

  static const int defaultSteps = 20;
  static const double defaultCfgScale = 7;
  static const double defaultDenoise = 1;
  static const int defaultClipSkip = 1;
  static const int defaultWidth = 512;
  static const int defaultHeight = 512;

  /// Placeholders substituted into the workflow before it is sent. Mirrors the
  /// replacement set of SillyTavern's `generateComfyImageCommon`.
  static const List<String> placeholders = [
    'prompt',
    'negative_prompt',
    'seed',
    'denoise',
    'clip_skip',
    'model',
    'vae',
    'sampler',
    'scheduler',
    'steps',
    'scale',
    'width',
    'height',
  ];

  /// `Default_Comfy_Workflow.json` from the SillyTavern repository.
  static const String defaultWorkflow = r'''
{
    "3": {
        "class_type": "KSampler",
        "inputs": {
            "cfg": "%scale%",
            "denoise": 1,
            "latent_image": ["5", 0],
            "model": ["4", 0],
            "negative": ["7", 0],
            "positive": ["6", 0],
            "sampler_name": "%sampler%",
            "scheduler": "%scheduler%",
            "seed": "%seed%",
            "steps": "%steps%"
        }
    },
    "4": {
        "class_type": "CheckpointLoaderSimple",
        "inputs": {
            "ckpt_name": "%model%"
        }
    },
    "5": {
        "class_type": "EmptyLatentImage",
        "inputs": {
            "batch_size": 1,
            "height": "%height%",
            "width": "%width%"
        }
    },
    "6": {
        "class_type": "CLIPTextEncode",
        "inputs": {
            "clip": ["4", 1],
            "text": "%prompt%"
        }
    },
    "7": {
        "class_type": "CLIPTextEncode",
        "inputs": {
            "clip": ["4", 1],
            "text": "%negative_prompt%"
        }
    },
    "8": {
        "class_type": "VAEDecode",
        "inputs": {
            "samples": ["3", 0],
            "vae": ["4", 2]
        }
    },
    "9": {
        "class_type": "SaveImage",
        "inputs": {
            "filename_prefix": "Glaze",
            "images": ["8", 0]
        }
    }
}
''';
}
