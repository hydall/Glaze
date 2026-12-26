import 'image_gen_models.dart';
import 'image_gen_services.dart';
import 'image_gen_settings_codec.dart';

/// Named presets of the image settings, like the API configs of the chat.
///
/// A preset is the connection and everything set for drawing with it: the
/// provider, its keys, the model and the model's parameters. The style and
/// reference libraries, the people, the ComfyUI workflows and the loaded model
/// catalogs are shared by all of them.
///
/// The fields of [ImageGenSettings] always hold the preset in use. Its entry in
/// `presets` is only brought up to date when another one is picked, so read the
/// one in use through [presetSettings].
extension ImageGenPresets on ImageGenSettings {
  static const _firstId = 'default';

  /// These settings with at least one preset. Settings saved before presets
  /// existed become the first one, unnamed.
  ImageGenSettings get withPresets {
    if (presets.any((p) => p.id == activePresetId)) return this;
    if (presets.isEmpty) {
      return copyWith(
        presets: const [ImageGenPreset(id: _firstId)],
        activePresetId: _firstId,
      );
    }
    return copyWith(activePresetId: presets.first.id);
  }

  ImageGenPreset get activePreset {
    final s = withPresets;
    return s.presets.firstWhere((p) => p.id == s.activePresetId);
  }

  /// What drawing with [preset] would use.
  ImageGenSettings presetSettings(ImageGenPreset preset) =>
      preset.id == withPresets.activePresetId ? this : _applying(preset);

  ImageGenSettings withPresetName(String name) {
    final s = withPresets;
    return s.copyWith(
      presets: [
        for (final p in s.presets)
          p.id == s.activePresetId ? p.copyWith(name: name) : p,
      ],
    );
  }

  /// These settings with preset [id] in use; unchanged for an unknown one.
  ImageGenSettings withPreset(String id) {
    final s = withPresets;
    if (id == s.activePresetId) return s;
    final target = s.presets.where((p) => p.id == id).firstOrNull;
    if (target == null) return s;
    return s._stored._applying(target);
  }

  /// These settings with a new, empty preset in use.
  ImageGenSettings withNewPreset({required String id, required String name}) {
    final s = withPresets._stored;
    final preset = ImageGenPreset(
      id: id,
      name: name,
      settings: _snapshot(
        const ImageGenSettings().withProvider(ImageGenProvider.chatGpt),
      ),
    );
    return s.copyWith(presets: [...s.presets, preset])._applying(preset);
  }

  /// These settings without the presets [ids]. When the one in use goes, the
  /// first one left takes over; when all go, an empty one does.
  ImageGenSettings withoutPresets(Set<String> ids) {
    final s = withPresets;
    final left = [
      for (final p in s.presets)
        if (!ids.contains(p.id)) p,
    ];
    if (left.length == s.presets.length) return s;
    if (left.isEmpty) {
      const empty = ImageGenPreset(id: _firstId);
      return s.copyWith(presets: const [empty])._applying(empty);
    }
    final next = s.copyWith(presets: left);
    return ids.contains(s.activePresetId) ? next._applying(left.first) : next;
  }

  /// The preset in use, written down in its entry.
  ImageGenSettings get _stored => copyWith(
    presets: [
      for (final p in presets)
        p.id == activePresetId ? p.copyWith(settings: _snapshot(this)) : p,
    ],
  );

  static Map<String, dynamic> _snapshot(ImageGenSettings s) {
    // Everything shared goes back to its default first, so that a preset does
    // not carry a copy of the reference pictures.
    final own = s._takingSharedFrom(const ImageGenSettings());
    return ImageGenSettingsCodec.toJson(own);
  }

  ImageGenSettings _applying(ImageGenPreset preset) =>
      ImageGenSettingsCodec.fromJson(
        preset.settings,
      )._takingSharedFrom(this).copyWith(activePresetId: preset.id);

  /// These settings with whatever does not belong to a preset taken from
  /// [other]. A new setting that is not about one connection belongs here.
  ImageGenSettings _takingSharedFrom(ImageGenSettings other) => copyWith(
    enabled: other.enabled,
    concurrentGeneration: other.concurrentGeneration,
    presets: other.presets,
    activePresetId: other.activePresetId,
    naisteraModels: other.naisteraModels,
    routmyModels: other.routmyModels,
    tensorart: tensorart.copyWith(tools: other.tensorart.tools),
    comfyui: comfyui.copyWith(workflows: other.comfyui.workflows),
    sendCharAvatar: other.sendCharAvatar,
    charAppearanceSource: other.charAppearanceSource,
    sendUserAvatar: other.sendUserAvatar,
    references: other.references,
    people: other.people,
    sendRefDescriptions: other.sendRefDescriptions,
    refInstructionEnabled: other.refInstructionEnabled,
    refInstruction: other.refInstruction,
    imageContextEnabled: other.imageContextEnabled,
    imageContextCount: other.imageContextCount,
    styles: other.styles,
    activeStyleId: other.activeStyleId,
  );
}
