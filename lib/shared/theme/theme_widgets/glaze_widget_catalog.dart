import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_provider.dart';
import '../../../core/utils/platform_paths.dart';
import '../../widgets/glass_surface.dart';
import '../../widgets/glaze_list_item.dart';
import '../../widgets/glaze_scaffold.dart';
import '../../widgets/glaze_spinner.dart';
import '../../widgets/menu_group.dart';
import '../../widgets/nav_tab_button.dart';

/// The `glaze` library a theme's widgets import: Glaze's own building blocks,
/// bound to the app's data by id, plus the screen the theme draws over.
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `Original` | — : Glaze's own screen (or chrome part) this widget replaces |
/// | `Tr` | `key`, `args` (list), `style`, `textAlign`, `maxLines` : a Glaze string |
/// | `GlazeScaffold` | `title`, `body`, `showBack`, `actions` (list), `hideHeader` |
/// | `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` |
/// | `MenuGroup` | `header`, `description`, `items` (list) |
/// | `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap`, `onLongPress` |
/// | `CharacterAvatar` | `id`, `size`, `radius` |
/// | `GlazeIcon` | `name` ([kGlazeIconNames]), `size`, `color` |
/// | `TabIcon` | `index`, `size`, `color` : the icon of Glaze's tab `index` |
/// | `Spinner` | `size`, `color` |
///
/// Everything a widget shows comes from data Glaze hands it
/// (theme_widget_data.dart) or from the theme itself; nothing here reaches
/// past the user's own library.
LocalWidgetLibrary createGlazeWidgets() => LocalWidgetLibrary(_widgets);

final Map<String, LocalWidgetBuilder> _widgets = {
  'Original': (context, source) => ThemeOriginal.of(context),
  'Tr': (context, source) {
    final key = source.v<String>(['key']) ?? '';
    final args = <String>[
      for (var i = 0; i < source.length(['args']); i++)
        source.v<Object>(['args', i])?.toString() ?? '',
    ];
    return Text(
      key.isEmpty ? '' : key.tr(args: args),
      style: ArgumentDecoders.textStyle(source, ['style']),
      textAlign: ArgumentDecoders.enumValue<TextAlign>(
        TextAlign.values,
        source,
        ['textAlign'],
      ),
      maxLines: source.v<int>(['maxLines']),
      overflow: source.v<int>(['maxLines']) == null
          ? null
          : TextOverflow.ellipsis,
    );
  },
  'GlazeScaffold': (context, source) => GlazeScaffold(
    title: source.v<String>(['title']),
    showBack: source.v<bool>(['showBack']) ?? true,
    hideHeader: source.v<bool>(['hideHeader']) ?? false,
    actions: source.isList(['actions']) ? source.childList(['actions']) : null,
    body: source.child(['body']),
  ),
  'GlassSurface': (context, source) => GlassSurface(
    borderRadius: BorderRadius.circular(source.v<double>(['radius']) ?? 16),
    onTap: source.voidHandler(['onTap']),
    onLongPress: source.voidHandler(['onLongPress']),
    enableRipple: source.voidHandler(['onTap']) != null,
    child: Padding(
      padding:
          ArgumentDecoders.edgeInsets(source, ['padding']) ?? EdgeInsets.zero,
      child: source.child(['child']),
    ),
  ),
  'MenuGroup': (context, source) => MenuGroup(
    header: source.v<String>(['header']),
    description: source.v<String>(['description']),
    items: source.childList(['items']),
  ),
  'ListItem': (context, source) => GlazeListItem(
    title: source.v<String>(['title']) ?? '',
    subtitle: source.v<String>(['subtitle']),
    leading: source.optionalChild(['leading']),
    trailing: source.optionalChild(['trailing']),
    selected: source.v<bool>(['selected']) ?? false,
    onTap: source.voidHandler(['onTap']),
    onLongPress: source.voidHandler(['onLongPress']),
  ),
  'CharacterAvatar': (context, source) => _CharacterAvatar(
    id: source.v<String>(['id']) ?? '',
    size: source.v<double>(['size']) ?? 40,
    radius: source.v<double>(['radius']),
  ),
  'GlazeIcon': (context, source) => Icon(
    _icons[source.v<String>(['name'])] ?? Icons.circle_outlined,
    size: source.v<double>(['size']),
    color: ArgumentDecoders.color(source, ['color']),
  ),
  'TabIcon': (context, source) {
    final index = source.v<int>(['index']) ?? 0;
    if (index < 0 || index >= kNavTabItems.length) {
      return const SizedBox.shrink();
    }
    final size = source.v<double>(['size']) ?? 24;
    final color =
        ArgumentDecoders.color(source, ['color']) ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SvgPicture.string(
      '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="${kNavTabItems[index].svgPath}"/></svg>',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  },
  'Spinner': (context, source) => GlazeSpinner(
    size: source.v<double>(['size']),
    color: ArgumentDecoders.color(source, ['color']),
  ),
};

/// The icons `GlazeIcon` knows by name. Named rather than by code point so
/// the release build keeps them (icon fonts are tree-shaken).
const Map<String, IconData> _icons = {
  'add': Icons.add_rounded,
  'back': Icons.arrow_back_rounded,
  'forward': Icons.arrow_forward_rounded,
  'close': Icons.close_rounded,
  'check': Icons.check_rounded,
  'search': Icons.search_rounded,
  'settings': Icons.settings_outlined,
  'tune': Icons.tune_rounded,
  'more': Icons.more_horiz_rounded,
  'more_vert': Icons.more_vert_rounded,
  'menu': Icons.menu_rounded,
  'chat': Icons.chat_bubble_outline_rounded,
  'chats': Icons.forum_outlined,
  'person': Icons.person_outline_rounded,
  'people': Icons.people_outline_rounded,
  'book': Icons.menu_book_outlined,
  'bookmark': Icons.bookmark_outline_rounded,
  'star': Icons.star_outline_rounded,
  'star_filled': Icons.star_rounded,
  'heart': Icons.favorite_outline_rounded,
  'heart_filled': Icons.favorite_rounded,
  'edit': Icons.edit_outlined,
  'delete': Icons.delete_outline_rounded,
  'copy': Icons.copy_rounded,
  'share': Icons.ios_share_rounded,
  'download': Icons.download_rounded,
  'upload': Icons.upload_rounded,
  'image': Icons.image_outlined,
  'palette': Icons.palette_outlined,
  'brush': Icons.brush_outlined,
  'api': Icons.hub_outlined,
  'key': Icons.key_outlined,
  'cloud': Icons.cloud_outlined,
  'sync': Icons.sync_rounded,
  'refresh': Icons.refresh_rounded,
  'info': Icons.info_outline_rounded,
  'help': Icons.help_outline_rounded,
  'warning': Icons.warning_amber_rounded,
  'lock': Icons.lock_outline_rounded,
  'globe': Icons.public_rounded,
  'explore': Icons.explore_outlined,
  'home': Icons.home_outlined,
  'grid': Icons.grid_view_rounded,
  'list': Icons.view_list_rounded,
  'tools': Icons.build_outlined,
  'extension': Icons.extension_outlined,
  'magic': Icons.auto_awesome_outlined,
  'memory': Icons.psychology_outlined,
  'send': Icons.send_rounded,
  'chevron_right': Icons.chevron_right_rounded,
  'chevron_down': Icons.expand_more_rounded,
};

/// Names `GlazeIcon` accepts.
Iterable<String> get kGlazeIconNames => _icons.keys;

/// What a theme's image `source` may load: an image the theme bundles as a
/// `data:` URI, or one of the app's own assets. Anything else (a URL, a
/// path on disk) loads nothing.
ImageProvider? themeImageProvider(String? source) {
  if (source == null || source.isEmpty) return null;
  if (source.startsWith('data:')) {
    final hit = _dataImages[source];
    if (hit != null) return hit;
    final UriData data;
    try {
      data = UriData.parse(source);
    } on FormatException {
      return null;
    }
    if (!data.mimeType.startsWith('image/')) return null;
    final provider = MemoryImage(data.contentAsBytes());
    if (_dataImages.length >= 32) _dataImages.remove(_dataImages.keys.first);
    return _dataImages[source] = provider;
  }
  final uri = Uri.tryParse(source);
  if (uri == null || uri.hasScheme || source.startsWith('/')) return null;
  if (!source.startsWith('assets/')) return null;
  return AssetImage(source);
}

final _dataImages = <String, MemoryImage>{};

/// The screen (or chrome part) a theme widget is drawn in place of, for the
/// widget's `Original` to show.
class ThemeOriginal extends InheritedWidget {
  const ThemeOriginal({
    super.key,
    required this.original,
    required super.child,
  });

  final Widget original;

  static Widget of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeOriginal>()?.original ??
      const SizedBox.shrink();

  @override
  bool updateShouldNotify(ThemeOriginal oldWidget) =>
      !identical(oldWidget.original, original);
}

class _CharacterAvatar extends ConsumerWidget {
  const _CharacterAvatar({required this.id, required this.size, this.radius});

  final String id;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final character = ref.watch(characterByIdProvider(id));
    final path = character?.avatarPath;
    final resolved = path == null || path.isEmpty
        ? null
        : resolveGlazeThumbnailPath(path);
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final Widget image = resolved == null
        ? ColoredBox(
            color: scheme.surfaceContainerHighest,
            child: Center(
              child: Text(
                (character?.name.characters.firstOrNull ?? '?').toUpperCase(),
                style: TextStyle(
                  fontSize: size * 0.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        : Image(
            image: ResizeImage(
              FileImage(File(resolved)),
              width: (size * dpr).ceil(),
              allowUpscaling: false,
            ),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                ColoredBox(color: scheme.surfaceContainerHighest),
          );
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius ?? size / 2),
        child: image,
      ),
    );
  }
}
