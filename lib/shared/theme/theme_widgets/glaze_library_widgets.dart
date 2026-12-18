import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/state/character_folder_provider.dart';
import '../../../core/state/character_provider.dart';
import '../../../core/utils/platform_paths.dart';
import '../../../features/character_list/character_selection_provider.dart';
import '../../../features/character_list/character_sort.dart';
import '../../../features/character_list/filtered_characters_provider.dart';
import '../../../features/character_list/widgets/fitted_card_name.dart';
import '../../../features/character_list/widgets/hero_name_marquee.dart';
import '../../widgets/glaze_action_button.dart';
import '../../widgets/glaze_fab.dart';
import '../../widgets/menu_group.dart';
import '../../widgets/selection_bar.dart';
import 'glaze_widget_catalog.dart';
import 'theme_widget_data.dart';

/// The `glaze` widgets for libraries and covers (glaze_widget_catalog.dart
/// lists them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `CharacterQuery` | `folder` (a folder id, or `"__favorites__"`), `favOnly`, `sort` (`name`, `date`, `lastChat`), `dir` (`asc`, `desc`), `search`, `builder` |
/// | `CharacterCover` | `id`, `width`, `full` (the art, not its thumbnail), `fallback` (default true) : the character's art filling its box, or a panel with their initial |
/// | `FittedText` | `text`, `style`, `maxLines`, `minSize`, `growSize` : shrinks to fit its lines without breaking a word; with `growSize`, a short one grows while it fits one line |
/// | `Marquee` | `text`, `style`, `inset`, `lines` (stays still while it fits in them, default 1), `reducedMotionLines` (wraps to these with reduced motion; unbounded when unset) : runs across when it does not fit |
/// | `Pager` | `children`, `ids` + `current` (or `index`), `onChanged`, `swipe` : pages side by side; `onChanged` adds the page's id (or index) as `value` |
/// | `Fab` | `label`, `icon`, `onTap` |
/// | `ActionButton` | `icon`, `label`, `tone` (`primary`, `neutral`), `expand`, `onTap` |
/// | `SelectionBar` | `count`, `allSelected`, `onCancel`, `onSelectAll`, `onMore` |
/// | `Tap` | `child`, `onTap`, `onLongPress` (also a right-click), `radius` or `borderRadius` : a ripple that keeps the text style around it |
/// | `IconButton` | `icon`, `size`, `color`, `tooltip`, `onPressed` |
/// | `MenuItem` | `label`, `icon`, `subtitle`, `value`, `trailing`, `onTap` : a row of a `MenuGroup` |
/// | `MenuSwitch` | `label`, `description`, `value`, `onChanged` (`value` added) |
/// | `Find` | `list`, `key` (`id`), `value`, `fields` (list), `builder` : the first item whose `key` is `value`; the builder gets `found`, `index` and `item` (its `fields`) |
/// | `IfEqual` | `a`, `b`, `then`, `otherwise` : `then` when `a` equals `b` |
/// | `IfEmpty` | `value`, `then`, `otherwise` : `then` when `value` is missing, blank text or an empty list |
/// | `Fmt` | `text`, `args` (list or map), `style`, `maxLines`, `textAlign` : `{0}` / `{name}` filled in |
///
/// `CharacterQuery` hands its `builder` the library as the Characters screen
/// filters it, one card per variation group: `items` (as
/// `data.characters` gives them, plus `selected`), `ids`, `count`, `empty`,
/// `allSelected`.
final Map<String, LocalWidgetBuilder> glazeLibraryWidgets = {
  'CharacterQuery': (context, source) {
    // Every argument is read here, while rfw builds this widget: read later,
    // inside the Consumer, rfw would subscribe mid-build.
    final sort = _sortType(source.v<String>(['sort']));
    final dirArg = source.v<String>(['dir']);
    final dir = dirArg == 'asc'
        ? SortDir.asc
        : dirArg == 'desc'
        ? SortDir.desc
        : _defaultDir(sort);
    final folder = source.v<String>(['folder']);
    final favorites = folder == kFavoritesFolderId;
    final query = CharacterQuery(
      search: (source.v<String>(['search']) ?? '').trim(),
      favOnly: favorites || (source.v<bool>(['favOnly']) ?? false),
      tags: const [],
      minTokens: 0,
      maxTokens: 0,
      hasTokenFilter: false,
      sortBy: sort,
      sortDir: dir,
      folderId: favorites || folder == null || folder.isEmpty ? null : folder,
    );
    source.isMap(['builder']);
    return Consumer(
      builder: (context, ref, _) {
        final list = ref.watch(filteredCharactersProvider(query));
        final stats = ref.watch(variantGroupStatsProvider).value ?? const {};
        final selected = ref.watch(characterSelectionProvider).ids;
        return source.builder(
          ['builder'],
          <String, Object>{
            'items': <Object>[
              for (final c in list)
                <String, Object>{
                  for (final e in themeCharacterItem(c, stats).entries)
                    if (e.value != null) e.key: e.value!,
                  'selected': selected.contains(c.id),
                },
            ],
            'ids': <Object>[for (final c in list) c.id],
            'count': list.length,
            'empty': list.isEmpty,
            'allSelected':
                list.isNotEmpty && list.every((c) => selected.contains(c.id)),
          },
        );
      },
    );
  },
  'CharacterCover': (context, source) => _CharacterCover(
    id: source.v<String>(['id']) ?? '',
    width: source.v<double>(['width']),
    full: source.v<bool>(['full']) ?? false,
    fallback: source.v<bool>(['fallback']) ?? true,
  ),
  'FittedText': (context, source) {
    final style =
        ArgumentDecoders.textStyle(source, ['style']) ?? const TextStyle();
    final base = style.fontSize ?? 14;
    return FittedCardName(
      name: source.v<String>(['text']) ?? '',
      style: style.copyWith(fontSize: base),
      maxLines: (source.v<int>(['maxLines']) ?? 2).clamp(1, 6),
      minFontSize: source.v<double>(['minSize']) ?? math.min(11, base),
      growFontSize: source.v<double>(['growSize']),
    );
  },
  'Marquee': (context, source) => HeroNameMarquee(
    name: source.v<String>(['text']) ?? '',
    style: ArgumentDecoders.textStyle(source, ['style']) ?? const TextStyle(),
    inset: source.v<double>(['inset']) ?? 16,
    staticMaxLines: (source.v<int>(['lines']) ?? 1).clamp(1, 4),
    reducedMotionMaxLines: source.v<int>(['reducedMotionLines']),
  ),
  'Pager': (context, source) {
    final ids = <String>[
      for (var i = 0; i < source.length(['ids']); i++)
        source.v<String>(['ids', i]) ?? '',
    ];
    final current = source.v<String>(['current']);
    final at = current == null ? -1 : ids.indexOf(current);
    return _Pager(
      index: ids.isEmpty ? (source.v<int>(['index']) ?? 0) : (at < 0 ? 0 : at),
      // A current id that is gone (a deleted folder) moves to the first.
      lost: ids.isNotEmpty && current != null && at < 0,
      swipe: source.v<bool>(['swipe']) ?? true,
      onChanged: source.handler<ValueChanged<int>>(
        ['onChanged'],
        (trigger) =>
            (i) => trigger(<String, Object>{
              'value': ids.isEmpty ? i : ids[i.clamp(0, ids.length - 1)],
            }),
      ),
      children: source.childList(['children']),
    );
  },
  'Fab': (context, source) {
    final label = source.v<String>(['label']);
    return GlazeFab(
      label: label,
      tooltip: label ?? '',
      icon: glazeIconNamed(source.v<String>(['icon'])) ?? Icons.add_rounded,
      onTap: source.voidHandler(['onTap']),
    );
  },
  'SelectionBar': (context, source) => GlazeSelectionBar(
    count: source.v<int>(['count']) ?? 0,
    allSelected: source.v<bool>(['allSelected']) ?? false,
    onCancel: source.voidHandler(['onCancel']) ?? () {},
    onSelectAll: source.voidHandler(['onSelectAll']),
    onMore: source.voidHandler(['onMore']) ?? () {},
  ),
  'ActionButton': (context, source) => GlazeActionButton(
    icon: glazeIconNamed(source.v<String>(['icon'])) ?? Icons.circle_outlined,
    label: source.v<String>(['label']) ?? '',
    tone: source.v<String>(['tone']) == 'primary'
        ? GlazeActionTone.primary
        : GlazeActionTone.neutral,
    expand: source.v<bool>(['expand']) ?? false,
    onTap: source.voidHandler(['onTap']),
  ),
  'Tap': (context, source) {
    final radius = source.v<double>(['radius']);
    return Material(
      type: MaterialType.transparency,
      // Keeps the text style around it: a bare Material would put the
      // theme's body style in its place.
      textStyle: DefaultTextStyle.of(context).style,
      child: InkWell(
        borderRadius:
            ArgumentDecoders.borderRadius(source, [
              'borderRadius',
            ])?.resolve(Directionality.maybeOf(context)) ??
            (radius == null ? null : BorderRadius.circular(radius)),
        onTap: source.voidHandler(['onTap']),
        onLongPress: source.voidHandler(['onLongPress']),
        onSecondaryTap: source.voidHandler(['onLongPress']),
        child: source.optionalChild(['child']),
      ),
    );
  },
  'IconButton': (context, source) => IconButton(
    tooltip: source.v<String>(['tooltip']),
    iconSize: source.v<double>(['size']),
    color: ArgumentDecoders.color(source, ['color']),
    onPressed: source.voidHandler(['onPressed']),
    icon: Icon(
      glazeIconNamed(source.v<String>(['icon'])) ?? Icons.circle_outlined,
    ),
  ),
  'MenuItem': (context, source) => MenuItem(
    icon: glazeIconNamed(source.v<String>(['icon'])),
    label: source.v<String>(['label']) ?? '',
    subtitle: source.v<String>(['subtitle']),
    value: source.v<String>(['value']),
    trailing: source.optionalChild(['trailing']),
    onTap: source.voidHandler(['onTap']) ?? () {},
  ),
  'MenuSwitch': (context, source) => MenuSwitchItem(
    label: source.v<String>(['label']) ?? '',
    description: source.v<String>(['description']),
    value: source.v<bool>(['value']) ?? false,
    onChanged:
        source.handler<ValueChanged<bool>>(
          ['onChanged'],
          (trigger) =>
              (on) => trigger(<String, Object>{'value': on}),
        ) ??
        (_) {},
  ),
  'Find': (context, source) {
    final key = source.v<String>(['key']) ?? 'id';
    final value = themeScalar(source, ['value']);
    final count = source.length(['list']);
    for (var i = 0; i < count && value != null; i++) {
      if (themeScalar(source, ['list', i, key]) == value) {
        return source.builder(
          ['builder'],
          <String, Object>{
            'found': true,
            'index': i,
            'item': <String, Object>{
              for (var f = 0; f < source.length(['fields']); f++)
                if (source.v<String>(['fields', f]) case final String field)
                  if (themeScalar(source, ['list', i, field])
                      case final Object v)
                    field: v,
            },
          },
        );
      }
    }
    return source.builder(
      ['builder'],
      <String, Object>{
        'found': false,
        'index': -1,
        'item': const <String, Object>{},
      },
    );
  },
  'IfEmpty': (context, source) {
    final value = themeScalar(source, ['value']);
    final empty = switch (value) {
      null => !source.isMap(['value']) && source.length(['value']) == 0,
      final String text => text.trim().isEmpty,
      _ => false,
    };
    return (empty
            ? source.optionalChild(['then'])
            : source.optionalChild(['otherwise'])) ??
        const SizedBox.shrink();
  },
  'IfEqual': (context, source) {
    final a = themeScalar(source, ['a']);
    final b = themeScalar(source, ['b']);
    return (a == b
            ? source.optionalChild(['then'])
            : source.optionalChild(['otherwise'])) ??
        const SizedBox.shrink();
  },
  'Fmt': (context, source) {
    final maxLines = source.v<int>(['maxLines']);
    return Text(
      themeFormat(source.v<String>(['text']) ?? '', source),
      style: ArgumentDecoders.textStyle(source, ['style']),
      textAlign: ArgumentDecoders.enumValue<TextAlign>(
        TextAlign.values,
        source,
        ['textAlign'],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  },
};

/// The string, number or boolean at [key], or null. (rfw reads one type at
/// a time.)
Object? themeScalar(DataSource source, List<Object> key) =>
    source.v<String>(key) ??
    source.v<int>(key) ??
    source.v<double>(key) ??
    source.v<bool>(key);

SortType _sortType(String? raw) => switch (raw) {
  'name' => SortType.name,
  'lastChat' => SortType.lastChat,
  _ => SortType.date,
};

/// A to Z, newest first.
SortDir _defaultDir(SortType sort) =>
    sort == SortType.name ? SortDir.asc : SortDir.desc;

/// [text] with `{0}`, `{1}`… taken from the list `args`, or `{name}` from
/// the map `args`. A placeholder with no value is left out.
String themeFormat(String text, DataSource source) {
  if (!text.contains('{')) return text;
  final isList = source.isList(['args']);
  return text.replaceAllMapped(RegExp(r'\{([A-Za-z0-9_]{1,32})\}'), (m) {
    final key = m.group(1)!;
    final Object? value;
    if (isList) {
      final i = int.tryParse(key);
      value = i == null || i >= source.length(['args'])
          ? null
          : themeScalar(source, ['args', i]);
    } else {
      value = themeScalar(source, ['args', key]);
    }
    if (value == null) return '';
    if (value is double && value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return '$value';
  });
}

/// A character's art filling its box, or a panel in their card colour with
/// their initial.
class _CharacterCover extends ConsumerWidget {
  const _CharacterCover({
    required this.id,
    this.width,
    this.full = false,
    this.fallback = true,
  });

  final String id;

  /// The art itself rather than its thumbnail: for a large header.
  final bool full;

  /// Without art, a panel with the initial; off, nothing.
  final bool fallback;

  /// The width the art is decoded at; half the screen by default.
  final double? width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final character = ref.watch(characterByIdProvider(id));
    final path = character?.avatarPath;
    final resolved = path == null || path.isEmpty
        ? null
        : full
        ? resolveGlazeFilePath(path)
        : resolveGlazeThumbnailPath(path);
    final Widget fallback = !this.fallback
        ? const SizedBox.expand()
        : _CoverPanel(
            name: (character?.displayName?.trim().isNotEmpty ?? false)
                ? character!.displayName!.trim()
                : character?.name ?? '',
            color: character?.color,
          );
    if (resolved == null) return fallback;
    final media = MediaQuery.of(context);
    final w = width ?? math.min(media.size.width / 2, 300);
    return Image(
      image: ResizeImage(
        FileImage(File(resolved)),
        width: (w * media.devicePixelRatio).ceil(),
        allowUpscaling: false,
      ),
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      frameBuilder: (context, child, frame, sync) {
        if (sync || media.disableAnimations) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: const Duration(milliseconds: 150),
          child: child,
        );
      },
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _CoverPanel extends StatelessWidget {
  const _CoverPanel({required this.name, this.color});

  final String name;
  final String? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hex = color?.replaceFirst('#', '');
    final value = hex != null && hex.length == 6
        ? int.tryParse(hex, radix: 16)
        : null;
    // Lifted off the page: on near-black themes the cover would lose its
    // shape.
    final fill = value != null
        ? Color(0xFF000000 | value)
        : Color.alphaBlend(cs.onSurface.withValues(alpha: 0.14), cs.surface);
    final onDark =
        ThemeData.estimateBrightnessForColor(fill) == Brightness.dark;
    final trimmed = name.trim();
    return ColoredBox(
      color: fill,
      child: Align(
        alignment: const Alignment(0, -0.2),
        child: Text(
          trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
          style: TextStyle(
            fontSize: 56,
            fontWeight: FontWeight.w500,
            color: (onDark ? Colors.white : Colors.black).withValues(
              alpha: 0.7,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pages side by side; a swipe settles on a page and reports it, and a new
/// [index] slides there.
class _Pager extends StatefulWidget {
  const _Pager({
    required this.index,
    required this.swipe,
    this.lost = false,
    required this.children,
    this.onChanged,
  });

  final int index;
  final bool swipe;

  /// The page asked for is gone: report the first instead.
  final bool lost;
  final List<Widget> children;
  final ValueChanged<int>? onChanged;

  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  late final PageController _controller = PageController(
    initialPage: _clamped(widget.index),
  );

  /// A finger is moving the pages: where they settle is the user's pick.
  /// Pages the pager itself moves past (to follow [_Pager.index]) are not.
  bool _dragging = false;

  int _clamped(int i) =>
      widget.children.isEmpty ? 0 : i.clamp(0, widget.children.length - 1);

  @override
  void initState() {
    super.initState();
    _reportLost();
  }

  void _reportLost() {
    if (!widget.lost) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.lost) widget.onChanged?.call(0);
    });
  }

  @override
  void didUpdateWidget(covariant _Pager old) {
    super.didUpdateWidget(old);
    _reportLost();
    if (_dragging || !_controller.hasClients) return;
    final target = _clamped(widget.index);
    final current = _controller.page?.round() ?? target;
    if (current == target) return;
    if (MediaQuery.disableAnimationsOf(context) ||
        (current - target).abs() > 1) {
      _controller.jumpToPage(target);
    } else {
      _controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _dragging = true;
    } else if (n is ScrollEndNotification && _dragging) {
      _dragging = false;
      final page = _controller.page?.round();
      if (page != null && (page != _clamped(widget.index) || widget.lost)) {
        widget.onChanged?.call(page);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: PageView(
        controller: _controller,
        physics: widget.swipe ? null : const NeverScrollableScrollPhysics(),
        children: widget.children,
      ),
    );
  }
}
