import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_provider.dart';
import '../../../features/personas/persona_list_provider.dart';
import '../../../core/utils/platform_paths.dart';
import '../../widgets/glass_surface.dart';
import '../../widgets/glaze_list_item.dart';
import '../../widgets/glaze_scaffold.dart';
import '../../widgets/glaze_spinner.dart';
import '../../widgets/glaze_text_field.dart';
import '../../widgets/picker_search_field.dart';
import '../../widgets/menu_group.dart';
import '../../widgets/nav_tab_button.dart';
import 'glaze_catalog_widgets.dart';
import 'glaze_character_widgets.dart';
import 'glaze_history_widgets.dart';
import 'glaze_library_widgets.dart';
import 'glaze_more_widgets.dart';
import 'glaze_screen_widgets.dart';
import 'theme_element.dart';

/// The `glaze` library a theme's widgets import: Glaze's own building blocks,
/// bound to the app's data by id, plus the screen the theme draws over.
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `Original` | — : Glaze's own screen (or chrome part) this widget replaces |
/// | `Part` | `name`, `index`, `size`, `color` : in an element, a piece it was handed (theme_element.dart) |
/// | `Tr` | `key`, `args` (list), `count` (picks the plural form), `style`, `textAlign`, `maxLines` : a Glaze string |
/// | `GlazeScaffold` | `title`, `titleWidget`, `body`, `showBack`, `onBack`, `actions` (list), `flush`, `hideHeader` |
/// | `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` |
/// | `MenuGroup` | `header`, `description`, `items` (list) |
/// | `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap`, `onLongPress` |
/// | `CharacterAvatar` | `id`, `size`, `radius` |
/// | `GlazeIcon` | `name` ([kGlazeIconNames]), `size`, `color`, `shadow` |
/// | `TabIcon` | `index`, `size`, `color` : the icon of Glaze's tab `index` |
/// | `Spinner` | `size`, `color` |
/// | `TextField` | `id`, `hint`, `label`, `value`, `lines`, `bare` (no box: for a header), `autofocus`, `style`, `onChanged`, `onSubmitted` |
/// | `SearchField` | `id`, `hint`, `onSubmitted` |
/// | `PersonaAvatar` | `id`, `size`, `radius` |
///
/// Libraries, covers and text that fits: `CharacterQuery`, `CharacterCover`,
/// `FittedText`, `Marquee`, `Pager`, `Fab`, `SelectionBar`, `Fmt`
/// (glaze_library_widgets.dart). A character's page and text that opens:
/// `CharacterBio`, `Collapsible`, `AnimatedSize`, `FadeMask`,
/// `SelectableText`, `ScrollWithBar`, `GalleryQuery`, `GalleryTile`
/// (glaze_character_widgets.dart). The character catalog: `Catalog`
/// (glaze_catalog_widgets.dart).
///
/// A field keeps its text under its `id`: the widget reads it back as
/// `data.inputs.<id>`, and `data.matches.<id>` holds the library filtered by
/// it (theme_widget_view.dart). `onChanged` and `onSubmitted` fire their
/// event with the text added as `value`.
///
/// Everything a widget shows comes from data Glaze hands it
/// (theme_widget_data.dart) or from the theme itself; nothing here reaches
/// past the user's own library.
LocalWidgetLibrary createGlazeWidgets() => LocalWidgetLibrary({
  ..._widgets,
  ...glazeLibraryWidgets,
  ...glazeCharacterWidgets,
  ...glazeHistoryWidgets,
  ...glazeScreenWidgets,
  ...glazeMoreWidgets,
  ...glazeCatalogWidgets,
});

final Map<String, LocalWidgetBuilder> _widgets = {
  'Original': (context, source) => ThemeOriginal.of(context),
  'Part': (context, source) => ThemePart(
    name: source.v<String>(['name']) ?? '',
    index: source.v<int>(['index']),
    size: source.v<double>(['size']),
    color: ArgumentDecoders.color(source, ['color']),
  ),
  'Tr': (context, source) {
    final key = source.v<String>(['key']) ?? '';
    final args = <String>[
      for (var i = 0; i < source.length(['args']); i++)
        themeScalar(source, ['args', i])?.toString() ?? '',
    ];
    // A count picks the plural form: `count_chats` with 3 says "chats".
    final count = source.v<int>(['count']);
    return Text(
      key.isEmpty
          ? ''
          : count == null
          ? key.tr(args: args)
          : key.plural(count, args: args),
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
    titleWidget: source.optionalChild(['titleWidget']),
    showBack: source.v<bool>(['showBack']) ?? true,
    onBack: source.voidHandler(['onBack']),
    flushHeader: source.v<bool>(['flush']) ?? false,
    hideHeader: source.v<bool>(['hideHeader']) ?? false,
    drawHeader: source.v<bool>(['header']) ?? true,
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
    // Keeps a light icon legible over art.
    shadows: source.v<bool>(['shadow']) ?? false
        ? const [
            Shadow(blurRadius: 4, offset: Offset(0, 1), color: Colors.black),
          ]
        : null,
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
  'TextField': (context, source) => _ThemeField(
    id: source.v<String>(['id']) ?? '',
    hint: source.v<String>(['hint']),
    label: source.v<String>(['label']),
    initial: source.v<String>(['value']),
    lines: (source.v<int>(['lines']) ?? 1).clamp(1, 20),
    bare: source.v<bool>(['bare']) ?? false,
    autofocus: source.v<bool>(['autofocus']) ?? false,
    style: ArgumentDecoders.textStyle(source, ['style']),
    onChanged: _textHandler(source, 'onChanged'),
    onSubmitted: _textHandler(source, 'onSubmitted'),
  ),
  'SearchField': (context, source) => _ThemeField(
    id: source.v<String>(['id']) ?? '',
    hint: source.v<String>(['hint']),
    search: true,
    onSubmitted: _textHandler(source, 'onSubmitted'),
  ),
  'PersonaAvatar': (context, source) => _PersonaAvatar(
    id: source.v<String>(['id']) ?? '',
    size: source.v<double>(['size']) ?? 40,
    radius: source.v<double>(['radius']),
  ),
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
  'person_filled': Icons.person_rounded,
  'people': Icons.people_outline_rounded,
  'book': Icons.menu_book_outlined,
  'bookmark': Icons.bookmark_outline_rounded,
  'collections_bookmark': Icons.collections_bookmark_outlined,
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
  'filter': Icons.filter_list_rounded,
  'filter_off': Icons.filter_list_off_rounded,
  'sort': Icons.sort_rounded,
  'arrow_up': Icons.arrow_upward_rounded,
  'arrow_down': Icons.arrow_downward_rounded,
  'folder': Icons.folder_outlined,
  'folder_open': Icons.folder_open_rounded,
  'folder_new': Icons.create_new_folder_outlined,
  'folder_off': Icons.folder_off_outlined,
  'search_off': Icons.search_off_rounded,
  'error': Icons.error_outline_rounded,
  'casino': Icons.casino_outlined,
  'heart_broken': Icons.heart_broken_rounded,
  'hide': Icons.visibility_off_outlined,
  'file': Icons.file_open_outlined,
  'upload_file': Icons.upload_file_rounded,
  'link': Icons.link_rounded,
  'variations': Icons.dynamic_feed_rounded,
  'rename': Icons.drive_file_rename_outline,
  'select': Icons.check_circle_outline_rounded,
  'select_all': Icons.select_all_rounded,
  'history': Icons.history_rounded,
  'pin': Icons.push_pin_outlined,
  'gallery': Icons.photo_library_outlined,
  'tag': Icons.sell_outlined,
  'play': Icons.play_arrow_rounded,
  'chat_add': Icons.add_comment_outlined,
  'image_add': Icons.add_photo_alternate_outlined,
  'caret_down': Icons.keyboard_arrow_down_rounded,
  'caret_up': Icons.keyboard_arrow_up_rounded,
  'person_off': Icons.person_off_outlined,
  'check_circle': Icons.check_circle_rounded,
  'reply': Icons.subdirectory_arrow_right_rounded,
  'person_search': Icons.person_search_outlined,
};

/// Names `GlazeIcon` accepts.
Iterable<String> get kGlazeIconNames => _icons.keys;

/// The `GlazeIcon` named [name], or null.
IconData? glazeIconNamed(String? name) => _icons[name];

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
    return _Avatar(
      name: character?.name,
      path: path == null || path.isEmpty
          ? null
          : resolveGlazeThumbnailPath(path),
      size: size,
      radius: radius,
    );
  }
}

/// A round picture from disk, or the name's first letter.
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.name,
    required this.path,
    required this.size,
    this.radius,
  });

  final String? name;
  final String? path;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final resolved = path;
    final Widget image = resolved == null || resolved.isEmpty
        ? ColoredBox(
            color: scheme.surfaceContainerHighest,
            child: Center(
              child: Text(
                (name?.characters.firstOrNull ?? '?').toUpperCase(),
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

ValueChanged<String>? _textHandler(DataSource source, String key) =>
    source.handler<ValueChanged<String>>(
      [key],
      (trigger) =>
          (value) => trigger(<String, Object>{'value': value}),
    );

/// Where a theme's fields keep their text: the view that draws the widget
/// (theme_widget_view.dart) provides one.
class ThemeInputs extends InheritedWidget {
  const ThemeInputs({
    super.key,
    required this.values,
    required this.onInput,
    required super.child,
  });

  final Map<String, String> values;
  final void Function(String id, String text) onInput;

  static ThemeInputs? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ThemeInputs>();

  @override
  bool updateShouldNotify(ThemeInputs oldWidget) => false;
}

/// Most characters a theme field holds.
const _maxFieldLength = 2000;

class _ThemeField extends StatefulWidget {
  const _ThemeField({
    required this.id,
    this.hint,
    this.label,
    this.initial,
    this.lines = 1,
    this.search = false,
    this.bare = false,
    this.autofocus = false,
    this.style,
    this.onChanged,
    this.onSubmitted,
  });

  final String id;
  final String? hint;
  final String? label;
  final String? initial;
  final int lines;
  final bool search;
  final bool bare;
  final bool autofocus;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<_ThemeField> createState() => _ThemeFieldState();
}

class _ThemeFieldState extends State<_ThemeField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final inputs = ThemeInputs.maybeOf(context);
    final kept = inputs?.values[widget.id];
    _controller = TextEditingController(text: kept ?? widget.initial ?? '');
    if (kept == null && widget.id.isNotEmpty && inputs != null) {
      // Registers the field, so `data.matches.<id>` exists before any typing.
      final text = _controller.text;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => inputs.onInput(widget.id, text),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    if (widget.id.isNotEmpty) {
      ThemeInputs.maybeOf(context)?.onInput(widget.id, text);
    }
    widget.onChanged?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.search) {
      return PickerSearchField(
        controller: _controller,
        hint: widget.hint ?? '',
        onChanged: _changed,
      );
    }
    if (widget.bare) {
      final cs = Theme.of(context).colorScheme;
      final style =
          widget.style ?? TextStyle(color: cs.onSurface, fontSize: 18);
      return TextField(
        controller: _controller,
        autofocus: widget.autofocus,
        maxLines: widget.lines,
        minLines: widget.lines > 1 ? 1 : null,
        maxLength: _maxFieldLength,
        textInputAction: TextInputAction.search,
        cursorColor: cs.primary,
        style: style,
        onChanged: _changed,
        onSubmitted: widget.onSubmitted,
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          counterText: '',
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: widget.hint,
          hintStyle: style.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }
    return GlazeTextField(
      controller: _controller,
      hint: widget.hint,
      label: widget.label,
      maxLines: widget.lines,
      minLines: widget.lines > 1 ? 1 : null,
      onChanged: (text) => _changed(
        text.length > _maxFieldLength
            ? text.substring(0, _maxFieldLength)
            : text,
      ),
      onSubmitted: widget.onSubmitted,
    );
  }
}

class _PersonaAvatar extends ConsumerWidget {
  const _PersonaAvatar({required this.id, required this.size, this.radius});

  final String id;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final personas = ref.watch(personaListProvider).value ?? const [];
    final persona = personas.where((p) => p.id == id).firstOrNull;
    return _Avatar(
      name: persona?.name,
      path: resolveGlazeFilePath(persona?.avatarPath?.trim()),
      size: size,
      radius: radius,
    );
  }
}
