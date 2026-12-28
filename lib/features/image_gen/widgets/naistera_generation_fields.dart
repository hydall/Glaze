import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../shared/widgets/menu_group.dart';
import '../image_gen_models.dart';
import '../resold_novelai.dart';
import 'model_fields.dart';
import 'novelai_fields.dart';
import 'rows.dart' as rows;

/// Rows for the NovelAI models Naistera resells.
List<Widget> buildNaisteraGenerationFields(
  ImageGenSettings s, {
  required ValueChanged<ImageGenSettings> onUpdate,
  required ShowOptionsCallback showOptions,
}) {
  if (!NaisteraConstants.isNovelAIModel(s.naisteraModel)) return const [];
  return _generationFields(
    config: s.naisteraGeneration,
    rules: s.naisteraGenerationRules,
    takesNegative: s.naisteraSupportsNegativePrompt,
    qualityTagsOf: NaisteraConstants.novelAIModelFor(s.naisteraModel),
    update: (next) => onUpdate(s.copyWith(naisteraGeneration: next)),
    showOptions: showOptions,
  );
}

/// Rows for a NovelAI model picked under OpenAI or rout.my.
List<Widget> buildResoldNovelAIFields(
  ImageGenSettings s,
  ResoldNovelAI resold, {
  required ValueChanged<ImageGenSettings> onUpdate,
  required ShowOptionsCallback showOptions,
}) => [
  rows.ImageGenTextFieldItem(
    label: 'Negative prompt',
    value: s.resoldNovelAINegative,
    hint: 'lowres, bad anatomy',
    clearable: true,
    maxLines: 6,
    onChanged: (v) => onUpdate(s.copyWith(resoldNovelAINegative: v)),
  ),
  ..._generationFields(
    config: s.resoldNovelAI,
    rules: resold.rules,
    takesNegative: true,
    qualityTagsOf: resold.takesQualityTags ? resold.model : null,
    update: (next) => onUpdate(s.copyWith(resoldNovelAI: next)),
    showOptions: showOptions,
    takesSeed: resold.takesSeed,
    takesNoiseAndVariety: resold.takesNoiseAndVariety,
  ),
];

/// Named as in the NovelAI settings. Only what the selected model takes is
/// shown; an empty field leaves the value to the service.
List<Widget> _generationFields({
  required NaisteraGenerationSettings config,
  required NaisteraGenerationRules? rules,
  required bool takesNegative,
  required String? qualityTagsOf,
  required ValueChanged<NaisteraGenerationSettings> update,
  required ShowOptionsCallback showOptions,
  bool takesSeed = false,
  bool takesNoiseAndVariety = false,
}) {
  Widget number(
    String label,
    NaisteraRange range,
    num? value,
    ValueChanged<double?> onChanged,
  ) => rows.ImageGenTextFieldItem(
    label: '$label (${_number(range.min)}–${_number(range.max)})',
    value: value == null ? '' : _number(value),
    hint: _number(range.defaultValue),
    onChanged: (raw) {
      final text = raw.trim().replaceAll(',', '.');
      if (text.isEmpty) return onChanged(null);
      final parsed = double.tryParse(text);
      // A half-typed number keeps the last good one.
      if (parsed == null || !parsed.isFinite) return;
      onChanged(parsed.clamp(range.min, range.max).toDouble());
    },
  );

  final samplers = rules?.samplers ?? const <String>[];
  final sampler = samplers.contains(config.sampler)
      ? config.sampler
      : rules?.defaultSampler ?? '';

  const noises = NovelAIConstants.noiseSchedules;
  final noise = noises.contains(config.noiseSchedule)
      ? config.noiseSchedule
      : noises.first;

  return [
    if (samplers.length > 1)
      MenuSelectorItem(
        label: 'Sampler',
        currentValue: _samplerLabel(sampler),
        onTap: () => showOptions<String>(
          title: 'Sampler',
          items: samplers,
          labelBuilder: _samplerLabel,
          isSelected: (id) => id == sampler,
          onSelected: (id) => update(config.copyWith(sampler: id)),
        ),
      ),
    if (rules?.steps case final range? when !range.isFixed)
      number(
        'Steps',
        range,
        config.steps,
        (v) => update(config.copyWith(steps: v?.round())),
      ),
    if (rules?.scale case final range? when !range.isFixed)
      number(
        'Prompt guidance',
        range,
        config.scale,
        (v) => update(config.copyWith(scale: v)),
      ),
    if (rules?.cfgRescale case final range? when !range.isFixed)
      number(
        'CFG rescale',
        range,
        config.cfgRescale,
        (v) => update(config.copyWith(cfgRescale: v)),
      ),
    if (takesNoiseAndVariety)
      MenuSelectorItem(
        label: 'Noise schedule',
        currentValue: noise,
        onTap: () => showOptions<String>(
          title: 'Noise schedule',
          items: NovelAIConstants.noiseSchedules,
          labelBuilder: (id) => id,
          isSelected: (id) => id == noise,
          onSelected: (id) => update(config.copyWith(noiseSchedule: id)),
        ),
      ),
    if (takesSeed)
      rows.imageGenSeedField(
        seed: config.seed,
        max: 4294967295,
        onChanged: (seed) => update(config.copyWith(seed: seed)),
      ),
    if (takesNegative)
      MenuSelectorItem(
        label: 'Undesired content',
        description: 'imggen_naistera_uc_desc'.tr(),
        currentValue: ucPresetLabel(config.ucPreset),
        onTap: () => showOptions<String>(
          title: 'Undesired content',
          items: [
            NovelAIConstants.ucPresetNone,
            for (final preset in NovelAIConstants.ucPresets) preset.$1,
          ],
          labelBuilder: ucPresetLabel,
          isSelected: (id) => config.ucPreset == id,
          onSelected: (id) => update(config.copyWith(ucPreset: id)),
        ),
      ),
    if (qualityTagsOf != null)
      MenuSwitchItem(
        label: 'Add quality tags',
        description: NovelAIConstants.qualityTagsFor(qualityTagsOf),
        value: config.qualityTags,
        onChanged: (v) => update(config.copyWith(qualityTags: v)),
      ),
    if (takesNoiseAndVariety)
      MenuSwitchItem(
        label: 'Variety boost',
        description: 'Skip CFG on the early steps for more variation',
        value: config.varietyBoost,
        onChanged: (v) => update(config.copyWith(varietyBoost: v)),
      ),
  ];
}

String _samplerLabel(String id) {
  if (id == 'k_dpmpp_2m_sde') return 'DPM++ 2M SDE';
  for (final (samplerId, label) in NovelAIConstants.samplers) {
    if (samplerId == id) return label;
  }
  return id;
}

String _number(num value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
