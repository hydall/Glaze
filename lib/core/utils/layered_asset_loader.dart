import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

import '../../shared/theme/app_skin.dart';

/// Glaze's translations with the strings of the app layouts laid under them.
///
/// An app layout with screens of its own (lib/skins/) brings keys Glaze does
/// not have; they live in that layout's own folder ([AppSkin.translations])
/// so a sync can rewrite them without touching Glaze's files. Glaze's own
/// value wins on a key both have.
class LayeredAssetLoader extends AssetLoader {
  const LayeredAssetLoader({this.layers});

  /// Folders holding `<lang>.json`, in the order they are laid down. Null
  /// takes every registered layout's.
  final List<String>? layers;

  static const _root = RootBundleAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    final merged = <String, dynamic>{};
    final folders =
        layers ??
        [
          for (final skin in AppSkins.all)
            if (skin.translations != null) skin.translations!,
        ];
    for (final layer in folders) {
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
