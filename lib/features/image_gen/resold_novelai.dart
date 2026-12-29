import '../../core/llm/transport/endpoint_normalizer.dart';
import 'image_gen_models.dart';
import 'novelai_prompt.dart';
import 'services/image_prompt_builder.dart';
import 'services/negative_prompt_limit.dart';
import 'services/novelai_characters.dart';

/// What the service behind a NovelAI model lets the user tune, when the model
/// is picked under OpenAI or rout.my rather than under NovelAI itself.
class ResoldNovelAI {
  const ResoldNovelAI._({
    this.takesSeed = false,
    this.takesNoiseAndVariety = false,
    required this.model,
    required this.rules,
    required this.takesQualityTags,
    required this.splitsPeople,
    this.addsQualityTags = false,
  });

  final bool takesSeed;

  /// The noise schedule and Variety+: refused for V5.
  final bool takesNoiseAndVariety;

  /// NovelAI's own id of the model: its tags and presets are looked up by it.
  final String model;

  /// Null when the service ignores all of it.
  final NaisteraGenerationRules? rules;

  /// Whether the quality tags are left to the user. DDT always adds its own.
  final bool takesQualityTags;

  /// Whether the people of a prompt go in a field of their own.
  final bool splitsPeople;

  /// Whether the service adds quality tags of its own unless told not to. They
  /// would be there whatever the user picks, `no text` next to a speech bubble
  /// included.
  final bool addsQualityTags;

  /// AniworldAI refuses a longer character prompt.
  static const _maxCharacterLength = 1500;
  static const _scale = NaisteraRange(0, 10, 7);

  /// Null for any other model. [chatEndpoint] is the address used with
  /// "same as the chat" on.
  static ResoldNovelAI? of(ImageGenSettings s, {String chatEndpoint = ''}) {
    final (id, endpoint) = switch (s.apiType) {
      ImageGenApiType.openai => (
        s.customModel,
        s.useSameEndpoint ? chatEndpoint : s.customEndpoint,
      ),
      ImageGenApiType.routmy => (s.routmyModel, s.routmyMirror.baseUrl),
      _ => ('', ''),
    };
    if (!isNovelAIModelId(id)) return null;

    final model = _nativeId(id);
    if (isDdtEndpoint(endpoint)) {
      return ResoldNovelAI._(
        model: model,
        rules: null,
        takesQualityTags: false,
        splitsPeople: false,
      );
    }
    final aniworld = isAniworldEndpoint(endpoint);
    return ResoldNovelAI._(
      takesSeed: aniworld,
      takesNoiseAndVariety: aniworld && !NovelAIConstants.isV5(model),
      model: model,
      rules: _rules(id, model, aniworld: aniworld),
      takesQualityTags: true,
      splitsPeople: aniworld,
      addsQualityTags: aniworld,
    );
  }

  static NaisteraGenerationRules _rules(
    String id,
    String model, {
    required bool aniworld,
  }) {
    // Medium has one step count and one sampler.
    if (id.toLowerCase().contains('medium')) {
      return const NaisteraGenerationRules(scale: _scale);
    }
    // AniworldAI draws V5 High with 23 steps or more and its own sampler.
    if (aniworld && NovelAIConstants.isV5(model)) {
      return const NaisteraGenerationRules(
        steps: NaisteraRange(23, 28, 23),
        scale: _scale,
      );
    }
    return NaisteraGenerationRules.of('novelai-v4.5', const {})!;
  }

  /// [prompt] and the fields to send with it, under NovelAI's names. Only what
  /// the user set is there, plus the negative of the active style and, for
  /// AniworldAI, the people of the prompt: it reads them from their own field.
  (String, Map<String, Object>) request(ImageGenSettings s, String prompt) {
    final config = s.resoldNovelAI;
    final negative = negativeFor(prompt, negativePrompt(s));
    final split = splitNovelAICharacters(
      prompt,
      max: NovelAIConstants.isV5(model) ? 32 : 6,
    );
    final apart =
        splitsPeople &&
        split.characters.isNotEmpty &&
        split.characters.every((text) => text.length <= _maxCharacterLength);
    final scene = apart ? split.scene : prompt;
    return (
      takesQualityTags && config.qualityTags
          ? NaisteraConstants.addSceneTags(
              scene,
              NovelAIConstants.qualityTagsFor(model),
              // A line may be spoken in a part that is sent apart.
              lettering: promptAsksForLettering(prompt),
            )
          : scene,
      {
        ...?rules?.requestFields(
          steps: config.steps,
          sampler: config.sampler,
          scale: config.scale,
          cfgRescale: config.cfgRescale,
        ),
        if (addsQualityTags) 'quality_tags': false,
        if (negative.isNotEmpty) 'negative_prompt': negative,
        if (apart)
          'character_prompts': [
            for (final text in split.characters) {'prompt': text},
          ],
        if (takesSeed && config.seed >= 0) 'seed': config.seed,
        if (takesNoiseAndVariety &&
            NovelAIConstants.noiseSchedules.contains(config.noiseSchedule))
          'noise_schedule': config.noiseSchedule,
        if (takesNoiseAndVariety && config.varietyBoost) 'variety_boost': true,
      },
    );
  }

  /// The chosen preset, the user's own text, then the active style's.
  String negativePrompt(ImageGenSettings s) =>
      NovelAIConstants.resolveNegativePrompt(
        model: model,
        presetId: s.resoldNovelAI.ucPreset,
        userNegative: [
          s.resoldNovelAINegative.trim(),
          s.activeStyle?.negativePrompt.trim() ?? '',
        ].where((text) => text.isNotEmpty).join(', '),
      ).trim();

  static String _nativeId(String id) {
    final lower = id.toLowerCase();
    final native = RegExp(r'nai-diffusion-[a-z0-9-]+').firstMatch(lower);
    if (native != null) return native.group(0)!;
    if (RegExp(r'4[-._]5').hasMatch(lower)) return 'nai-diffusion-4-5-full';
    if (RegExp(r'v?4(\D|$)').hasMatch(lower)) return 'nai-diffusion-4-full';
    if (RegExp(r'v?3(\D|$)').hasMatch(lower)) return 'nai-diffusion-3';
    return 'nai-diffusion-5-full';
  }
}

/// DDT (ddtnew.com).
bool isDdtEndpoint(String endpoint) => _isHost(endpoint, 'ddtnew.com');

/// AniworldAI (https://novelai.api.aniworldai.org).
bool isAniworldEndpoint(String endpoint) => _isHost(endpoint, 'aniworldai.org');

/// rout.my entered as an address of one's own, either mirror.
bool isRoutmyEndpoint(String endpoint) => _isHost(endpoint, 'rout.my');

bool _isHost(String endpoint, String domain) {
  final host = Uri.tryParse(EndpointNormalizer.baseUrl(endpoint))?.host ?? '';
  return host == domain || host.endsWith('.$domain');
}
