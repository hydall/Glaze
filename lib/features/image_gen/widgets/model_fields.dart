import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../shared/widgets/menu_group.dart';
import '../image_gen_models.dart';
import '../resold_novelai.dart';
import 'naistera_generation_fields.dart';
import 'rows.dart' as rows;

/// Callback for showing a single-select options bottom sheet from a
/// model-field row. Kept here so the row constructors don't have to
/// know about [BuildContext] or modal sheet plumbing.
typedef ShowOptionsCallback =
    void Function<T>({
      required String title,
      required List<T> items,
      required String Function(T) labelBuilder,
      required bool Function(T) isSelected,
      required void Function(T) onSelected,
    });

/// Model-field rows for the Naistera image-gen API.
///
/// The model list comes from the catalog loaded via the refresh button
/// (`GET /api/models`) and falls back to the shipped shortlist until then —
/// mirroring the upstream extension, which also stopped hardcoding the
/// Naistera model names.
List<Widget> buildNaisteraModelFields(
  ImageGenSettings s, {
  required bool isFetching,
  required VoidCallback onFetchModels,
  required ValueChanged<ImageGenSettings> onUpdate,
  required ShowOptionsCallback showOptions,
}) {
  // Settings written by older builds can still hold a retired model label
  // ('nano banana'), so the selector matches on the normalized id.
  final catalog = s.naisteraModels.map((m) => m.id).toList();
  final model = catalog.contains(s.naisteraModel)
      ? s.naisteraModel
      : NaisteraConstants.normalizeModel(s.naisteraModel);
  final items = catalog.isEmpty
      ? NaisteraConstants.models.map((e) => e.$1).toList()
      : catalog;

  return [
    // MenuSelectorItem has no trailing slot, so the refresh button sits
    // beside it in a row of its own.
    Row(
      children: [
        Expanded(
          child: MenuSelectorItem(
            label: 'imggen_model'.tr(),
            currentValue: s.naisteraModelLabel(model),
            onTap: () => showOptions<String>(
              title: 'imggen_model'.tr(),
              items: items,
              labelBuilder: s.naisteraModelLabel,
              isSelected: (v) => model == v,
              onSelected: (v) => onUpdate(s.copyWith(naisteraModel: v)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: rows.ImageGenFetchButton(
            isFetching: isFetching,
            onPressed: onFetchModels,
          ),
        ),
      ],
    ),
    MenuSelectorItem(
      label: 'imggen_aspect_ratio'.tr(),
      currentValue: s.naisteraAspectRatio,
      onTap: () => showOptions<String>(
        title: 'imggen_aspect_ratio'.tr(),
        items: NaisteraConstants.aspectRatios,
        labelBuilder: (v) => v,
        isSelected: (v) => s.naisteraAspectRatio == v,
        onSelected: (v) => onUpdate(s.copyWith(naisteraAspectRatio: v)),
      ),
    ),
    // Only models whose catalog entry has `negative_prompt: true` take one.
    // Same row as the NovelAI provider field.
    if (s.naisteraSupportsNegativePrompt)
      rows.ImageGenTextFieldItem(
        label: 'Negative prompt',
        value: s.naisteraNegativePrompt,
        hint: 'lowres, bad anatomy',
        clearable: true,
        maxLines: 6,
        onChanged: (v) => onUpdate(s.copyWith(naisteraNegativePrompt: v)),
      ),
    ...buildNaisteraGenerationFields(
      s,
      onUpdate: onUpdate,
      showOptions: showOptions,
    ),
    MenuSelectorItem(
      label: 'imggen_char_descriptions'.tr(),
      description: 'imggen_char_descriptions_desc'.tr(),
      currentValue: _descriptionsModeLabel(s.naisteraCharacterDescriptionsMode),
      onTap: () => showOptions<CharacterDescriptionsMode>(
        title: 'imggen_char_descriptions'.tr(),
        items: CharacterDescriptionsMode.values,
        labelBuilder: _descriptionsModeLabel,
        isSelected: (v) => s.naisteraCharacterDescriptionsMode == v,
        onSelected: (v) =>
            onUpdate(s.copyWith(naisteraCharacterDescriptionsMode: v)),
      ),
    ),
  ];
}

String _descriptionsModeLabel(CharacterDescriptionsMode mode) => switch (mode) {
  CharacterDescriptionsMode.none => 'imggen_char_descriptions_none'.tr(),
  CharacterDescriptionsMode.asIs => 'imggen_char_descriptions_as_is'.tr(),
  CharacterDescriptionsMode.characterPrompt =>
    'imggen_char_descriptions_prompt'.tr(),
};

/// Model-field rows for the rout.my image-gen API. The model list comes from
/// the catalog loaded via the refresh button (`GET /v1/models`) and falls back
/// to the shipped shortlist until then.
List<Widget> buildRoutmyModelFields(
  ImageGenSettings s, {
  required bool isFetching,
  required VoidCallback onFetchModels,
  required ValueChanged<ImageGenSettings> onUpdate,
  required ShowOptionsCallback showOptions,
}) {
  const seedreamModel = 'bytedance/seedream-5.0-pro';
  final resold = ResoldNovelAI.of(s);
  final model = s.routmyModel;
  final aspect = s.routmyAspectRatio;
  final size = s.routmyImageSize;
  final quality = s.routmyQuality;
  final catalog = s.routmyModels.map((m) => m.id).toList();
  final items = catalog.isEmpty
      ? RoutMyConstants.models.map((e) => e.$1).toList()
      : catalog;
  final availableImageSizes = model == seedreamModel
      ? RoutMyConstants.seedreamImageSizes
      : RoutMyConstants.imageSizes;

  return [
    // MenuSelectorItem has no trailing slot, so the refresh button sits
    // beside it in a row of its own.
    Row(
      children: [
        Expanded(
          child: MenuSelectorItem(
            label: 'Model',
            currentValue: s.routmyModelLabel(model),
            onTap: () => showOptions<String>(
              title: 'Model',
              items: items,
              labelBuilder: s.routmyModelLabel,
              isSelected: (v) => model == v,
              onSelected: (v) {
                final seedreamSize =
                    v == seedreamModel &&
                        size != customImageSizeOption &&
                        !RoutMyConstants.seedreamImageSizes.contains(size)
                    ? '2K'
                    : size;
                onUpdate(
                  s.copyWith(routmyModel: v, routmyImageSize: seedreamSize),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: rows.ImageGenFetchButton(
            isFetching: isFetching,
            onPressed: onFetchModels,
          ),
        ),
      ],
    ),
    MenuSelectorItem(
      label: 'Aspect Ratio',
      currentValue: aspect,
      onTap: () => showOptions<String>(
        title: 'Aspect Ratio',
        items: RoutMyConstants.aspectRatios,
        labelBuilder: (v) => v,
        isSelected: (v) => aspect == v,
        onSelected: (v) => onUpdate(s.copyWith(routmyAspectRatio: v)),
      ),
    ),
    MenuSelectorItem(
      label: 'Resolution',
      currentValue: size == customImageSizeOption
          ? customImageSizeOption
          : size,
      onTap: () => showOptions<String>(
        title: 'Resolution',
        items: [...availableImageSizes, customImageSizeOption],
        labelBuilder: (v) =>
            v == customImageSizeOption ? 'imggen_size_custom'.tr() : v,
        isSelected: (v) => size == v,
        onSelected: (v) => onUpdate(s.copyWith(routmyImageSize: v)),
      ),
    ),
    if (size == customImageSizeOption)
      ...rows.imageGenCustomSizeFields(
        width: s.routmyCustomWidth,
        height: s.routmyCustomHeight,
        onWidthChanged: (v) => onUpdate(s.copyWith(routmyCustomWidth: v)),
        onHeightChanged: (v) => onUpdate(s.copyWith(routmyCustomHeight: v)),
      ),
    // Quality is a setting of the GPT models.
    if (model != seedreamModel && resold == null)
      MenuSelectorItem(
        label: 'Quality',
        currentValue: quality == 'hd' ? 'HD' : 'Standard',
        onTap: () => showOptions<String>(
          title: 'Quality',
          items: ['standard', 'hd'],
          labelBuilder: (v) => v == 'hd' ? 'HD' : 'Standard',
          isSelected: (v) => quality == v,
          onSelected: (v) => onUpdate(s.copyWith(routmyQuality: v)),
        ),
      ),
    if (resold != null)
      ...buildResoldNovelAIFields(
        s,
        resold,
        onUpdate: onUpdate,
        showOptions: showOptions,
      ),
  ];
}

/// Model-field rows for the OpenAI image-gen API. The "fetch models"
/// suffix is rendered inline — the spinner is bound to [isFetching]
/// and the refresh icon calls [onFetchModels].
List<Widget> buildOpenaiModelFields(
  ImageGenSettings s, {
  required bool isFetching,
  required VoidCallback onFetchModels,
  required ValueChanged<ImageGenSettings> onUpdate,
  required ShowOptionsCallback showOptions,
  // The address used while "same as the chat" is on.
  String chatEndpoint = '',
}) {
  final resold = ResoldNovelAI.of(s, chatEndpoint: chatEndpoint);
  final sizes = resold == null
      ? OpenAIConstants.sizes
      : [
          for (final (_, width, height) in NovelAIConstants.resolutionPresets)
            if (width * height <= NovelAIConstants.freeMaxPixels)
              '${width}x$height',
        ];
  return [
    rows.ImageGenTextFieldItem(
      label: 'Model',
      value: s.customModel,
      hint: 'gpt-image-1.5',
      onChanged: (v) => onUpdate(s.copyWith(customModel: v)),
      suffix: rows.ImageGenFetchButton(
        isFetching: isFetching,
        onPressed: onFetchModels,
      ),
    ),
    MenuSelectorItem(
      label: 'Image Size',
      currentValue: s.openaiSize == customImageSizeOption
          ? customImageSizeOption
          : s.openaiSize,
      onTap: () => showOptions<String>(
        title: 'Image Size',
        items: [...sizes, customImageSizeOption],
        labelBuilder: (v) =>
            v == customImageSizeOption ? 'imggen_size_custom'.tr() : v,
        isSelected: (v) => s.openaiSize == v,
        onSelected: (v) => onUpdate(s.copyWith(openaiSize: v)),
      ),
    ),
    if (s.openaiSize == customImageSizeOption)
      ...rows.imageGenCustomSizeFields(
        width: s.openaiCustomWidth,
        height: s.openaiCustomHeight,
        onWidthChanged: (v) => onUpdate(s.copyWith(openaiCustomWidth: v)),
        onHeightChanged: (v) => onUpdate(s.copyWith(openaiCustomHeight: v)),
      ),
    if (resold == null)
      MenuSelectorItem(
        label: 'Quality',
        currentValue: s.openaiQuality == 'hd' ? 'HD' : 'Standard',
        onTap: () => showOptions<String>(
          title: 'Quality',
          items: OpenAIConstants.qualities,
          labelBuilder: (v) => v == 'hd' ? 'HD' : 'Standard',
          isSelected: (v) => s.openaiQuality == v,
          onSelected: (v) => onUpdate(s.copyWith(openaiQuality: v)),
        ),
      ),
    if (resold != null)
      ...buildResoldNovelAIFields(
        s,
        resold,
        onUpdate: onUpdate,
        showOptions: showOptions,
      ),
  ];
}

/// Model-field rows for the Gemini image-gen API. Currently Gemini is
/// the default `else` branch — it shares the openai-compatible
/// connection path but uses its own aspect-ratio and resolution lists.
List<Widget> buildGeminiModelFields(
  ImageGenSettings s,
  ValueChanged<ImageGenSettings> onUpdate,
  ShowOptionsCallback showOptions,
) {
  return [
    rows.ImageGenTextFieldItem(
      label: 'Model',
      value: s.customModel,
      hint: GeminiConstants.defaultModel,
      onChanged: (v) => onUpdate(s.copyWith(customModel: v)),
    ),
    MenuSelectorItem(
      label: 'Aspect Ratio',
      currentValue: s.geminiAspectRatio,
      onTap: () => showOptions<String>(
        title: 'Aspect Ratio',
        items: GeminiConstants.aspectRatios,
        labelBuilder: (v) => v,
        isSelected: (v) => s.geminiAspectRatio == v,
        onSelected: (v) => onUpdate(s.copyWith(geminiAspectRatio: v)),
      ),
    ),
    MenuSelectorItem(
      label: 'Resolution',
      currentValue: s.geminiImageSize == customImageSizeOption
          ? customImageSizeOption
          : s.geminiImageSize,
      onTap: () => showOptions<String>(
        title: 'Resolution',
        items: [...GeminiConstants.imageSizes, customImageSizeOption],
        labelBuilder: (v) =>
            v == customImageSizeOption ? 'imggen_size_custom'.tr() : v,
        isSelected: (v) => s.geminiImageSize == v,
        onSelected: (v) => onUpdate(s.copyWith(geminiImageSize: v)),
      ),
    ),
    if (s.geminiImageSize == customImageSizeOption)
      ...rows.imageGenCustomSizeFields(
        width: s.geminiCustomWidth,
        height: s.geminiCustomHeight,
        onWidthChanged: (v) => onUpdate(s.copyWith(geminiCustomWidth: v)),
        onHeightChanged: (v) => onUpdate(s.copyWith(geminiCustomHeight: v)),
      ),
  ];
}
