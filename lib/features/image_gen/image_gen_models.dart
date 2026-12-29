import 'package:freezed_annotation/freezed_annotation.dart';

import 'image_gen_constants.dart';
import 'naistera_generation_rules.dart';

export 'image_gen_constants.dart';
export 'naistera_generation_rules.dart';

part 'image_gen_models.freezed.dart';

/// The API a request is written for. Which service it goes to is the
/// provider's business, see `ImageGenProvider`.
enum ImageGenApiType {
  openai,
  xai,
  gemini,
  naistera,
  routmy,
  openrouter,
  electronhub,
  a1111,
  novelai,
  comfyui,
  tensorart,
}

extension ImageGenApiTypeLabel on ImageGenApiType {
  /// Protocol name shown in the settings sheet.
  String get label => switch (this) {
    ImageGenApiType.openai => 'OpenAI (Images)',
    ImageGenApiType.xai => 'xAI Imagine',
    ImageGenApiType.gemini => 'Google Gemini',
    ImageGenApiType.naistera => 'Naistera',
    ImageGenApiType.routmy => 'rout.my',
    ImageGenApiType.openrouter => 'OpenRouter',
    ImageGenApiType.electronhub => 'Electron Hub',
    ImageGenApiType.a1111 => 'AUTOMATIC1111 / Forge',
    ImageGenApiType.novelai => 'NovelAI',
    ImageGenApiType.comfyui => 'ComfyUI',
    ImageGenApiType.tensorart => 'Tensor Art',
  };
}

/// Where the character appearance attached to a generation comes from.
///
/// Models that accept reference images send the avatar; models that do not
/// (or the user's choice) send the appearance text written in the character
/// card instead.
enum CharacterAppearanceSource {
  /// The character avatar travels as a reference image.
  image,

  /// The appearance text of the character card travels in the prompt.
  description,
}

/// How the character / persona appearance descriptions reach a Naistera
/// prompt.
///
/// Ported from https://github.com/0xl0cal/sillyimages
/// (`naisteraCharacterDescriptionsMode`).
enum CharacterDescriptionsMode {
  /// Never append them.
  none,

  /// `Character descriptions:` block with one `- {{char}}: ...` line each.
  asIs,

  /// NovelAI character prompts — one `\| description` line per character,
  /// persona first.
  characterPrompt,
}

/// One model of the Naistera catalog as served by `GET /api/models`.
///
/// The catalog is fetched in the settings sheet and persisted, so reference
/// support follows what the API says instead of a hardcoded deny-list.
@freezed
abstract class NaisteraModelInfo with _$NaisteraModelInfo {
  const factory NaisteraModelInfo({
    required String id,
    @Default('') String name,
    @Default(true) bool references,

    /// Catalog `negative_prompt` flag — only these models get one sent.
    @Default(false) bool negativePrompt,

    /// Catalog `parameters` as served — see [NaisteraGenerationRules].
    @Default({}) Map<String, dynamic> parameters,
  }) = _NaisteraModelInfo;
}

/// Sampling choices for a NovelAI model another service resells. A null number and
/// an empty sampler leave the value to the service.
@freezed
abstract class NaisteraGenerationSettings with _$NaisteraGenerationSettings {
  const factory NaisteraGenerationSettings({
    int? steps,
    @Default('') String sampler,
    double? scale,
    double? cfgRescale,

    /// NovelAI undesired-content preset put in front of the negative prompt.
    @Default(NovelAIConstants.ucPresetNone) String ucPreset,
    @Default(false) bool qualityTags,

    /// Taken by AniworldAI only. An empty schedule leaves it to the service.
    @Default(-1) int seed,
    @Default('') String noiseSchedule,
    @Default(false) bool varietyBoost,
  }) = _NaisteraGenerationSettings;
}

/// One image model of the rout.my catalog as served by `GET /v1/models`.
///
/// [supportsEdits] mirrors the catalog's `endpoints` field: when the model
/// advertises `v1/images/edits`, reference images are routed there and the
/// reference UI is shown; generation-only models get their references gated
/// off. The catalog is fetched in the settings sheet and persisted.
@freezed
abstract class RoutmyModelInfo with _$RoutmyModelInfo {
  const factory RoutmyModelInfo({
    required String id,
    @Default('') String name,
    @Default(false) bool supportsEdits,
  }) = _RoutmyModelInfo;
}

/// xAI Imagine connection and per-model parameters.
@freezed
abstract class XaiImageSettings with _$XaiImageSettings {
  const factory XaiImageSettings({
    @Default('') String apiKey,
    @Default('') String endpoint,
    @Default('grok-imagine-image-2.0') String model,
    @Default('1:1') String aspectRatio,
    @Default('1k') String resolution,
    @Default('medium') String quality,
    @Default(1024) int customWidth,
    @Default(1024) int customHeight,
  }) = _XaiImageSettings;
}

/// One entry of the shared reference library: an image plus the trigger names
/// that pull it into a prompt.
///
/// [name] is a comma-separated alias list. [description] is sent to the
/// provider next to the image when `sendRefDescriptions` is on, so the model
/// knows *who* the picture shows. [novelaiType] is the NovelAI Precise
/// Reference type of this entry; empty follows the provider setting.
@freezed
abstract class ReferenceImage with _$ReferenceImage {
  const factory ReferenceImage({
    required String name,
    required String imageData,
    @Default('match') String matchMode,
    @Default('') String description,
    @Default(true) bool enabled,
    @Default('') String novelaiType,

    /// The character whose chats the entry is for; empty for every chat.
    @Default('') String charId,
  }) = _ReferenceImage;
}

/// How a person reaches the image model.
enum ImagePersonMode {
  image,

  /// Pictures with the appearance next to them.
  both,
  text,
  off;

  bool get sendsPictures => this == image || this == both;
  bool get sendsText => this == text || this == both;
}

/// What an appearance is written in.
enum ImageLook { words, tags }

/// What the image model is given about one character or persona. [id] comes
/// from `characterPersonId` / `personaPersonId`.
@freezed
abstract class ImagePerson with _$ImagePerson {
  const factory ImagePerson({
    required String id,

    /// Null until the user picks one: the shared switches decide.
    ImagePersonMode? mode,

    /// Only for a persona. A character's is a field of its card.
    @Default('') String appearance,

    /// The same appearance as tags, for models that read the prompt as tags.
    @Default('') String tags,

    /// Which of the two goes to a model of words and to a model of tags. Null
    /// until the user picks one: see `ImageGenPeople.lookOf`.
    ImageLook? lookForWords,
    ImageLook? lookForTags,

    /// Whether the avatar is one of the pictures.
    @Default(true) bool avatar,

    /// Files under the data root, relative to it.
    @Default([]) List<String> pictures,
  }) = _ImagePerson;
}

/// A named prompt style. The active style replaces whatever `style` the model
/// wrote into the image tag; with no active style the tag's own style wins.
///
/// [negativePrompt] is appended to the provider's own negative prompt, so a
/// style can steer away from artifacts it tends to produce. Providers without a
/// negative prompt ignore it.
@freezed
abstract class ImageStyle with _$ImageStyle {
  const factory ImageStyle({
    required String id,
    required String name,
    @Default('') String value,
    @Default('') String negativePrompt,
  }) = _ImageStyle;
}

@freezed
abstract class OpenRouterImageSettings with _$OpenRouterImageSettings {
  const factory OpenRouterImageSettings({
    @Default('') String apiKey,
    @Default('') String endpoint,
    @Default('google/gemini-2.5-flash-image') String model,
    @Default('1:1') String aspectRatio,
    @Default('1K') String imageSize,
    @Default(1024) int customWidth,
    @Default(1024) int customHeight,
  }) = _OpenRouterImageSettings;
}

@freezed
abstract class ElectronHubImageSettings with _$ElectronHubImageSettings {
  const factory ElectronHubImageSettings({
    @Default('') String apiKey,
    @Default('') String endpoint,
    @Default('gpt-image-1') String model,
    @Default('1024x1024') String size,
    @Default('standard') String quality,
    @Default(1024) int customWidth,
    @Default(1024) int customHeight,
  }) = _ElectronHubImageSettings;
}

/// AUTOMATIC1111 / Forge / reForge `txt2img` parameters.
@freezed
abstract class A1111ImageSettings with _$A1111ImageSettings {
  const factory A1111ImageSettings({
    @Default('') String endpoint,
    @Default('') String apiKey,
    @Default('') String model,
    @Default(512) int width,
    @Default(512) int height,
    @Default(false) bool customSize,
    @Default(20) int steps,
    @Default(7.0) double cfgScale,
    @Default('Euler a') String sampler,
    @Default('Automatic') String scheduler,
    @Default(-1) int seed,
    @Default(1) int clipSkip,
    @Default('') String promptPrefix,
    @Default('') String negativePrompt,
    @Default('') String vae,
    @Default(false) bool restoreFaces,
    @Default(false) bool enableHr,
    @Default('') String hrUpscaler,
    @Default(2.0) double hrScale,
    @Default(0.7) double denoisingStrength,
    @Default(0) int hrSecondPassSteps,
    @Default(false) bool adetailerFace,
  }) = _A1111ImageSettings;
}

/// NovelAI Image Generation connection and sampling parameters.
@freezed
abstract class NovelAIImageSettings with _$NovelAIImageSettings {
  const factory NovelAIImageSettings({
    @Default('') String apiKey,
    @Default('') String endpoint,
    @Default('nai-diffusion-4-5-full') String model,
    @Default('k_euler_ancestral') String sampler,
    @Default('karras') String noiseSchedule,
    @Default(28) int steps,
    @Default(5.0) double scale,
    @Default(0.0) double cfgRescale,
    @Default(832) int width,
    @Default(1216) int height,
    @Default(false) bool customSize,
    @Default(-1) int seed,
    @Default('') String negativePrompt,
    @Default('light') String ucPreset,
    @Default(true) bool qualityToggle,
    @Default(false) bool varietyBoost,

    /// Refuse a picture that would cost Anlas instead of requesting it.
    @Default(false) bool neverSpendAnlas,

    /// Send reference pictures. Off until asked for: NovelAI charges Anlas for
    /// each of them on every plan.
    @Default(false) bool sendReferences,

    // Precise Reference: the type applies to every reference whose library
    // entry does not pick its own; the rest applies to all. Outfit,
    // [referenceSameOutfit] and Strength above 1 are V5 only, Fidelity is
    // V4.5 only.
    @Default('character&style') String referenceType,
    @Default(true) bool referenceSameOutfit,
    @Default(1.0) double referenceStrength,
    @Default(1.0) double referenceFidelity,
  }) = _NovelAIImageSettings;
}

/// One named ComfyUI API-format workflow.
///
/// [json] is the graph exactly as ComfyUI's "Export Workflow (API)" writes it,
/// with the `%placeholder%` tokens left for the provider to substitute.
@freezed
abstract class ComfyUiWorkflow with _$ComfyUiWorkflow {
  const factory ComfyUiWorkflow({
    required String id,
    required String name,
    @Default('') String json,
  }) = _ComfyUiWorkflow;
}

/// ComfyUI connection, sampler parameters and the workflow library.
///
/// An empty [activeWorkflowId] (or one that no longer matches an entry) means
/// the shipped [ComfyUiConstants.defaultWorkflow] is used. References are not
/// supported — the workflow decides what extra nodes (and images) it loads.
@freezed
abstract class ComfyUiImageSettings with _$ComfyUiImageSettings {
  const factory ComfyUiImageSettings({
    @Default('') String endpoint,
    @Default('') String apiKey,
    @Default([]) List<ComfyUiWorkflow> workflows,
    @Default('') String activeWorkflowId,
    @Default('') String model,
    @Default('') String vae,
    @Default('DDIM') String sampler,
    @Default('normal') String scheduler,
    @Default(20) int steps,
    @Default(7.0) double cfgScale,
    @Default(-1) int seed,
    @Default(1.0) double denoise,
    @Default(1) int clipSkip,
    @Default(512) int width,
    @Default(512) int height,
    @Default(false) bool customSize,
    @Default('') String promptPrefix,
    @Default('') String negativePrompt,
  }) = _ComfyUiImageSettings;

  const ComfyUiImageSettings._();

  /// Selected workflow, or null when the shipped default graph is active.
  ComfyUiWorkflow? get activeWorkflow {
    if (activeWorkflowId.isEmpty) return null;
    for (final workflow in workflows) {
      if (workflow.id == activeWorkflowId) return workflow;
    }
    return null;
  }

  /// Prompt-substitution source: the active workflow's JSON, or an empty string
  /// so the provider falls back to [ComfyUiConstants.defaultWorkflow].
  String get activeWorkflowJson => activeWorkflow?.json.trim() ?? '';
}

/// One input of a TensorArt generation tool as reported by `tool/list`.
@freezed
abstract class TensorArtToolInput with _$TensorArtToolInput {
  const factory TensorArtToolInput({
    required String type,
    @Default('') String description,
    @Default('') String format,

    /// The ARRAY schema requires `assetId` / `assetUri` / `type` alongside the
    /// uploaded URL. Those tools can only take references when the upload
    /// response actually carries those fields.
    @Default(false) bool requiresAssetFields,
  }) = _TensorArtToolInput;

  const TensorArtToolInput._();

  String get _description => description.toLowerCase();

  bool get isString => type == 'STRING';
  bool get isInteger => type == 'INTEGER';
  bool get isFile => type == 'FILE';
  bool get isArray => type == 'ARRAY';

  bool get isPrompt =>
      isString &&
      (_description.contains('prompt') || description.contains('提示词'));

  bool get isAspectRatio =>
      isString &&
      (_description.contains('aspect') ||
          _description.contains('ratio') ||
          description.contains('比例'));

  bool get isImageSize =>
      isString &&
      (_description.contains('size') ||
          _description.contains('resolution') ||
          description.contains('尺寸'));

  bool get isWidth => isInteger && _description.contains('width');

  bool get isHeight => isInteger && _description.contains('height');

  bool get isCount =>
      isInteger &&
      (_description.contains('count') || _description.contains('number'));
}

/// One generation tool of the TensorArt catalog.
@freezed
abstract class TensorArtTool with _$TensorArtTool {
  const factory TensorArtTool({
    required String name,
    @Default('') String description,
    @Default('') String taskType,
    @Default('') String estimatedCost,
    @Default([]) List<TensorArtToolInput> inputs,
    @Default(true) bool imageOutput,
  }) = _TensorArtTool;

  const TensorArtTool._();

  bool get supportsReferenceImages =>
      inputs.any((input) => input.isFile || input.isArray);

  bool get usesIntegerDimensions =>
      inputs.any((input) => input.isWidth) &&
      inputs.any((input) => input.isHeight);

  bool get usesStringDimensions => inputs.any((input) => input.isImageSize);

  bool get usesAspectRatio => inputs.any((input) => input.isAspectRatio);

  bool get usesCount => inputs.any((input) => input.isCount);
}

/// TensorArt / Tusi connection, tool selection and request parameters.
@freezed
abstract class TensorArtImageSettings with _$TensorArtImageSettings {
  const factory TensorArtImageSettings({
    @Default('') String accessKey,

    /// Empty means "derive from the key prefix" — TensorArt or Tusi.
    @Default('') String endpoint,
    @Default(TensorArtConstants.defaultTool) String toolName,
    @Default('1:1') String aspectRatio,
    @Default('1K') String imageSize,
    @Default(1024) int width,
    @Default(1024) int height,
    @Default(1) int count,

    /// Catalog last loaded from `tool/list`. Empty until the user refreshes.
    @Default([]) List<TensorArtTool> tools,
  }) = _TensorArtImageSettings;

  const TensorArtImageSettings._();

  TensorArtTool? get selectedTool {
    for (final tool in tools) {
      if (tool.name == toolName) return tool;
    }
    return null;
  }

  bool get supportsReferences => selectedTool?.supportsReferenceImages ?? false;

  /// Catalog label for a tool name — the description wins when it is present,
  /// otherwise the raw id. Tools not in the fetched catalog still render.
  String toolLabel(String name) {
    for (final tool in tools) {
      if (tool.name != name) continue;
      final description = tool.description.trim();
      return description.isEmpty ? tool.name : description;
    }
    return name;
  }
}

/// The address, key and model of a service that is not in use. The one in use
/// lives in the fields of its protocol.
@freezed
abstract class ImageGenConnection with _$ImageGenConnection {
  const factory ImageGenConnection({
    @Default('') String endpoint,
    @Default('') String apiKey,
    @Default('') String model,

    /// OpenAI and Gemini only, like [googleKeyHeader].
    @Default(false) bool useSameEndpoint,
    @Default(false) bool googleKeyHeader,
  }) = _ImageGenConnection;

  const ImageGenConnection._();

  bool get isBlank =>
      endpoint.trim().isEmpty && apiKey.trim().isEmpty && !useSameEndpoint;
}

/// A named set of image settings, see `ImageGenPresets`. [settings] is in the
/// form `ImageGenSettingsCodec` writes.
@freezed
abstract class ImageGenPreset with _$ImageGenPreset {
  const factory ImageGenPreset({
    required String id,
    @Default('') String name,
    @Default({}) Map<String, dynamic> settings,
  }) = _ImageGenPreset;
}

@freezed
abstract class ImageGenSettings with _$ImageGenSettings {
  const factory ImageGenSettings({
    @Default(false) bool enabled,

    /// Fire every image tag of a message at the same time. Off by default:
    /// the images of one message are generated one at a time, each finished
    /// from start to end before the next one starts.
    @Default(false) bool concurrentGeneration,
    @Default(ImageGenApiType.openai) ImageGenApiType apiType,

    /// See `ImageGenProvider`. Empty in settings saved before providers
    /// existed; read `provider` instead, which works it out.
    @Default('') String providerId,

    /// Connections of the services not in use, by service id.
    @Default({}) Map<String, ImageGenConnection> connections,

    /// See `ImageGenPresets`. Empty in settings saved before presets existed.
    @Default([]) List<ImageGenPreset> presets,
    @Default('') String activePresetId,
    @Default(true) bool useSameEndpoint,
    @Default('') String customEndpoint,
    @Default('') String customApiKey,
    @Default('') String customModel,

    /// Gemini only: send the key as `x-goog-api-key`, the way Google's own
    /// API takes it, instead of `Authorization: Bearer`, which proxies take.
    /// Google's own host always gets the header, whatever this says.
    @Default(false) bool geminiGoogleKeyHeader,
    @Default('1024x1024') String openaiSize,
    @Default('standard') String openaiQuality,
    @Default(1024) int openaiCustomWidth,
    @Default(1024) int openaiCustomHeight,
    @Default('1:1') String geminiAspectRatio,
    @Default('1K') String geminiImageSize,
    @Default(1024) int geminiCustomWidth,
    @Default(1024) int geminiCustomHeight,
    @Default('') String naisteraApiKey,
    @Default(NaisteraConstants.defaultModel) String naisteraModel,
    @Default('1:1') String naisteraAspectRatio,

    /// Sent only to models whose catalog entry has `negative_prompt: true`.
    @Default('') String naisteraNegativePrompt,
    @Default(NaisteraGenerationSettings())
    NaisteraGenerationSettings naisteraGeneration,

    /// Catalog last loaded from `GET /api/models`. Empty until the user hits
    /// refresh — [NaisteraConstants.models] is the fallback shortlist.
    @Default([]) List<NaisteraModelInfo> naisteraModels,
    @Default(CharacterDescriptionsMode.asIs)
    CharacterDescriptionsMode naisteraCharacterDescriptionsMode,

    /// For a NovelAI model picked under OpenAI or rout.my, see [ResoldNovelAI].
    @Default(NaisteraGenerationSettings())
    NaisteraGenerationSettings resoldNovelAI,
    @Default('') String resoldNovelAINegative,
    @Default('') String routmyApiKey,
    @Default('google/gemini-3.1-flash-image-preview') String routmyModel,
    @Default('1:1') String routmyAspectRatio,
    @Default('1K') String routmyImageSize,
    @Default(1024) int routmyCustomWidth,
    @Default(1024) int routmyCustomHeight,
    @Default('standard') String routmyQuality,

    /// Which rout.my host to call — the global one by default, the RU mirror
    /// as an option. Both serve the same catalog.
    @Default(RoutMyMirror.global) RoutMyMirror routmyMirror,

    /// Catalog last loaded from `GET /v1/models`. Empty until the user hits
    /// refresh — [RoutMyConstants.models] is the fallback shortlist.
    @Default([]) List<RoutmyModelInfo> routmyModels,
    @Default(XaiImageSettings()) XaiImageSettings xai,
    @Default(OpenRouterImageSettings()) OpenRouterImageSettings openrouter,
    @Default(ElectronHubImageSettings()) ElectronHubImageSettings electronhub,
    @Default(A1111ImageSettings()) A1111ImageSettings a1111,
    @Default(NovelAIImageSettings()) NovelAIImageSettings novelai,
    @Default(ComfyUiImageSettings()) ComfyUiImageSettings comfyui,
    @Default(TensorArtImageSettings()) TensorArtImageSettings tensorart,
    // Reference handling — shared by every provider that accepts references.
    @Default(false) bool sendCharAvatar,
    @Default(CharacterAppearanceSource.image)
    CharacterAppearanceSource charAppearanceSource,
    @Default(false) bool sendUserAvatar,
    @Default([]) List<ReferenceImage> references,
    @Default([]) List<ImagePerson> people,
    @Default(true) bool sendRefDescriptions,
    @Default(true) bool refInstructionEnabled,
    @Default('') String refInstruction,
    @Default(false) bool imageContextEnabled,
    @Default(1) int imageContextCount,
    // Style library. An empty [activeStyleId] means "no style" — the style
    // written by the model into the image tag is used as-is.
    @Default([]) List<ImageStyle> styles,
    @Default('') String activeStyleId,
  }) = _ImageGenSettings;

  const ImageGenSettings._();

  /// Effective critical instruction sent with reference images, or an empty
  /// string when the user switched it off.
  String get effectiveRefInstruction {
    if (!refInstructionEnabled) return '';
    final raw = refInstruction.trim();
    return raw.isEmpty ? defaultReferenceInstruction : raw;
  }

  /// Whether the character avatar is attached as a reference image.
  bool get sendsCharAvatarImage =>
      sendCharAvatar && charAppearanceSource == CharacterAppearanceSource.image;

  /// Whether the character's appearance text is appended to the prompt.
  bool get sendsCharAppearanceText =>
      sendCharAvatar &&
      charAppearanceSource == CharacterAppearanceSource.description;

  /// Reference support of the selected Naistera model: the fetched catalog
  /// when it knows the model, the shipped deny-list otherwise.
  bool get naisteraSupportsReferences {
    final id = NaisteraConstants.normalizeModel(naisteraModel);
    for (final model in naisteraModels) {
      if (model.id == id || model.id == naisteraModel) return model.references;
    }
    return NaisteraConstants.supportsReferences(naisteraModel);
  }

  /// Negative-prompt support of the selected Naistera model: the fetched
  /// catalog when it knows the model, NovelAI-only otherwise.
  bool get naisteraSupportsNegativePrompt {
    final id = NaisteraConstants.normalizeModel(naisteraModel);
    for (final model in naisteraModels) {
      if (model.id == id || model.id == naisteraModel) {
        return model.negativePrompt;
      }
    }
    return NaisteraConstants.supportsNegativePrompt(naisteraModel);
  }

  /// What the selected Naistera model lets the user tune, or null when its
  /// parameters are unknown.
  NaisteraGenerationRules? get naisteraGenerationRules {
    final id = NaisteraConstants.normalizeModel(naisteraModel);
    for (final model in naisteraModels) {
      if (model.id == id || model.id == naisteraModel) {
        return NaisteraGenerationRules.of(id, model.parameters);
      }
    }
    return NaisteraGenerationRules.of(id, const {});
  }

  /// Human-readable label of a Naistera model id — the catalog name when it is
  /// known, then the shipped shortlist, then the raw id.
  String naisteraModelLabel(String id) {
    for (final model in naisteraModels) {
      if (model.id == id) {
        return model.name.trim().isEmpty ? model.id : model.name;
      }
    }
    for (final model in NaisteraConstants.models) {
      if (model.$1 == id) return model.$2;
    }
    return id;
  }

  /// Reference support of the selected rout.my model: the fetched catalog when
  /// it knows the model (its `endpoints` decide), the shipped classification
  /// otherwise.
  bool get routmySupportsReferences {
    for (final model in routmyModels) {
      if (model.id == routmyModel) {
        // A catalog without an `endpoints` field cannot say either way; the
        // shipped gpt-image rule still opens references for those models.
        return model.supportsEdits ||
            RoutMyConstants.supportsReferences(routmyModel);
      }
    }
    return RoutMyConstants.supportsReferences(routmyModel);
  }

  /// Human-readable label of a rout.my model id — the catalog name when it is
  /// known, then the shipped shortlist, then the raw id.
  String routmyModelLabel(String id) {
    for (final model in routmyModels) {
      if (model.id == id) {
        return model.name.trim().isEmpty ? model.id : model.name;
      }
    }
    return RoutMyConstants.labelFor(id);
  }

  /// Active style, or null when "no style" is selected.
  ImageStyle? get activeStyle {
    if (activeStyleId.isEmpty) return null;
    for (final style in styles) {
      if (style.id == activeStyleId) return style;
    }
    return null;
  }
}
