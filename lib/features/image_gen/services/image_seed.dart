import 'dart:math';

import '../image_gen_models.dart';
import '../resold_novelai.dart';

/// The seed setting that means "another one for every picture".
const randomImageSeed = -1;

/// Forge and ComfyUI take no seed above this.
const maxLocalImageSeed = 0x7FFFFFFF;

/// The seed typed as [text]. An empty field asks for a random one; a text that
/// is not a number keeps [current].
int parseImageSeed(String text, {required int current, required int max}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return randomImageSeed;
  return int.tryParse(trimmed)?.clamp(randomImageSeed, max) ?? current;
}

/// The seed the active service draws with, or null when it has no such
/// setting. [chatEndpoint] is the address used with "same as the chat" on.
int? imageSeedOf(ImageGenSettings settings, {String chatEndpoint = ''}) =>
    switch (settings.apiType) {
      ImageGenApiType.novelai => settings.novelai.seed,
      ImageGenApiType.a1111 => settings.a1111.seed,
      ImageGenApiType.comfyui => settings.comfyui.seed,
      _
          when ResoldNovelAI.of(
                settings,
                chatEndpoint: chatEndpoint,
              )?.takesSeed ??
              false =>
        settings.resoldNovelAI.seed,
      _ => null,
    };

/// [settings] with a random seed already drawn, so the request can be shown
/// with the number it really carries.
ImageGenSettings withDrawnSeed(
  ImageGenSettings settings, {
  String chatEndpoint = '',
}) {
  final seed = imageSeedOf(settings, chatEndpoint: chatEndpoint);
  if (seed == null || seed >= 0) return settings;
  final drawn = Random().nextInt(maxLocalImageSeed);
  return switch (settings.apiType) {
    ImageGenApiType.novelai => settings.copyWith(
      novelai: settings.novelai.copyWith(seed: drawn),
    ),
    ImageGenApiType.a1111 => settings.copyWith(
      a1111: settings.a1111.copyWith(seed: drawn),
    ),
    ImageGenApiType.comfyui => settings.copyWith(
      comfyui: settings.comfyui.copyWith(seed: drawn),
    ),
    _ => settings.copyWith(
      resoldNovelAI: settings.resoldNovelAI.copyWith(seed: drawn),
    ),
  };
}
