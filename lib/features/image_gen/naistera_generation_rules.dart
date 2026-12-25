import 'image_gen_constants.dart';

/// Allowed values of one numeric parameter.
class NaisteraRange {
  final num min;
  final num max;
  final num defaultValue;

  const NaisteraRange(this.min, this.max, this.defaultValue);

  /// Medium takes a single step count, which leaves nothing to pick.
  bool get isFixed => min >= max;

  static NaisteraRange? tryParse(Object? json) {
    if (json is! Map) return null;
    final (min, max, value) = (json['min'], json['max'], json['default']);
    if (min is! num || max is! num) return null;
    return NaisteraRange(min, max, value is num ? value : min);
  }
}

/// Sampling parameters a Naistera model takes, as its catalog entry lists them
/// under `parameters`. The API refuses a value outside of them, and they
/// differ per model. A null part is not accepted by the model.
class NaisteraGenerationRules {
  final NaisteraRange? steps;
  final NaisteraRange? scale;
  final NaisteraRange? cfgRescale;
  final List<String> samplers;
  final String defaultSampler;

  const NaisteraGenerationRules({
    this.steps,
    this.scale,
    this.cfgRescale,
    this.samplers = const [],
    this.defaultSampler = '',
  });

  /// The rules for [model]. [parameters] is what the catalog says; a catalog
  /// saved before Glaze read them has none, and the shipped copy stands in.
  static NaisteraGenerationRules? of(
    String model,
    Map<String, dynamic> parameters,
  ) => parameters.isEmpty
      ? _shipped[NaisteraConstants.normalizeModel(model)]
      : _parse(parameters);

  static NaisteraGenerationRules _parse(Map<String, dynamic> json) {
    final sampler = json['sampler'];
    final choices = sampler is Map ? sampler['choices'] : null;
    final value = sampler is Map ? sampler['default'] : null;
    return NaisteraGenerationRules(
      steps: NaisteraRange.tryParse(json['steps']),
      scale: NaisteraRange.tryParse(json['scale']),
      cfgRescale: NaisteraRange.tryParse(json['cfg_rescale']),
      samplers: choices is List
          ? choices.whereType<String>().toList()
          : const [],
      defaultSampler: value is String ? value : '',
    );
  }

  static const _samplers = [
    'k_euler_ancestral',
    'k_euler',
    'k_dpmpp_2m',
    'k_dpmpp_2m_sde',
    'k_dpmpp_2s_ancestral',
    'k_dpmpp_sde',
  ];

  static const _shipped = {
    'novelai-v4.5': NaisteraGenerationRules(
      steps: NaisteraRange(1, 28, 23),
      scale: NaisteraRange(0, 10, 7),
      cfgRescale: NaisteraRange(0, 1, 0),
      samplers: _samplers,
      defaultSampler: 'k_euler_ancestral',
    ),
    'novelai-v5': NaisteraGenerationRules(
      steps: NaisteraRange(1, 23, 23),
      scale: NaisteraRange(0, 10, 7),
      cfgRescale: NaisteraRange(0, 1, 0),
      samplers: _samplers,
      defaultSampler: 'k_euler_ancestral',
    ),
    'novelai-v5-medium': NaisteraGenerationRules(
      steps: NaisteraRange(14, 14, 14),
      scale: NaisteraRange(0, 10, 7),
      samplers: ['k_euler_ancestral'],
      defaultSampler: 'k_euler_ancestral',
    ),
  };

  /// The request fields for the chosen values: only what the user set and the
  /// model takes, brought into its range. The service fills in the rest.
  Map<String, Object> requestFields({
    int? steps,
    String sampler = '',
    double? scale,
    double? cfgRescale,
  }) {
    num? fit(num? value, NaisteraRange? range) =>
        value == null || range == null || range.isFixed
        ? null
        : value.clamp(range.min, range.max);
    return {
      'steps': ?fit(steps, this.steps)?.round(),
      if (samplers.length > 1 && samplers.contains(sampler)) 'sampler': sampler,
      'scale': ?fit(scale, this.scale)?.toDouble(),
      'cfg_rescale': ?fit(cfgRescale, this.cfgRescale)?.toDouble(),
    };
  }
}
