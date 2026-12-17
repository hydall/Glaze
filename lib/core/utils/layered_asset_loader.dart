import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

/// Glaze's translations with the strings of the app layouts laid under them.
///
/// An app layout ported from a fork (lib/skins/) brings keys Glaze does not
/// have; they live in that layout's own folder so a sync can rewrite them
/// without touching Glaze's files. Glaze's own value wins on a key both have.
class LayeredAssetLoader extends AssetLoader {
  const LayeredAssetLoader({
    this.layers = const ['assets/skins/glaze_r/translations'],
  });

  /// Folders holding `<lang>.json`, in the order they are laid down.
  final List<String> layers;

  static const _root = RootBundleAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final merged = <String, dynamic>{};
    for (final layer in layers) {
      try {
        merged.addAll(await _root.load(layer, locale) ?? const {});
      } catch (_) {
        // A layer without this language adds nothing.
      }
    }
    merged.addAll(await _root.load(path, locale) ?? const {});
    return merged;
  }
}
