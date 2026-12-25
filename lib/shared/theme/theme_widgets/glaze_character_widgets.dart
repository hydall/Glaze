import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../core/models/gallery_entry.dart';
import '../../../features/character_gallery/gallery_provider.dart';
import '../../../features/character_gallery/widgets/character_gallery_view.dart';
import '../../../features/character_list/widgets/character_bio_markdown.dart';

/// The `glaze` widgets for a character's page and for text that opens and
/// fades (glaze_widget_catalog.dart lists them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `CharacterBio` | `text`, `panel` (JanitorAI's dark panel, default false), `style` : the creator's notes as markdown (HTML is converted) |
/// | `Collapsible` | `child`, `maxHeight`, `color` : held to `maxHeight` with a fade until a chevron under it opens it; nothing to open when it fits |
/// | `AnimatedSize` | `child`, `duration` (ms) : eases into its child's new size |
/// | `FadeMask` | `child`, `begin`, `end` (alignments), `colors` (list), `stops` (list) : fades its child by the colours' opacity |
/// | `SelectableText` | `text`, `style` |
/// | `ScrollWithBar` | `child`, `bar` (builder), `from`, `to` (offsets) : a scrolling column with a bar drawn over it; the bar's builder gets `progress`, 0 until the scroll reaches `from`, 1 from `to` |
/// | `GalleryQuery` | `id`, `builder` : the character's images; the builder gets `loaded`, `count` and `images` (`index`, `label`) |
/// | `GalleryTile` | `id`, `index` : one image; a tap opens the viewer, a long press its actions |
final Map<String, LocalWidgetBuilder> glazeCharacterWidgets = {
  'CharacterBio': (context, source) => CharacterBioMarkdown(
    source.v<String>(['text']) ?? '',
    panel: source.v<bool>(['panel']) ?? false,
    style: source.isMap(['style'])
        ? ArgumentDecoders.textStyle(source, ['style'])
        : null,
  ),
  'Collapsible': (context, source) => _Collapsible(
    maxHeight: source.v<double>(['maxHeight']) ?? 84,
    color: ArgumentDecoders.color(source, ['color']),
    child: source.child(['child']),
  ),
  'AnimatedSize': (context, source) => AnimatedSize(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: source.v<int>(['duration']) ?? 220),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: source.child(['child']),
  ),
  'FadeMask': (context, source) {
    final colors = <Color>[
      for (var i = 0; i < source.length(['colors']); i++)
        ArgumentDecoders.color(source, ['colors', i]) ?? Colors.white,
    ];
    final stops = <double>[
      for (var i = 0; i < source.length(['stops']); i++)
        source.v<double>(['stops', i]) ?? 0,
    ];
    final child = source.child(['child']);
    if (colors.length < 2) return child;
    final gradient = LinearGradient(
      begin:
          ArgumentDecoders.alignment(source, ['begin']) ?? Alignment.topCenter,
      end:
          ArgumentDecoders.alignment(source, ['end']) ?? Alignment.bottomCenter,
      colors: colors,
      stops: stops.length == colors.length ? stops : null,
    );
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => gradient.createShader(bounds),
      child: child,
    );
  },
  'SelectableText': (context, source) => SelectableText(
    source.v<String>(['text']) ?? '',
    style: ArgumentDecoders.textStyle(source, ['style']),
  ),
  'ScrollWithBar': (context, source) {
    final from = source.v<double>(['from']) ?? 100;
    final to = source.v<double>(['to']) ?? from + 40;
    source.isMap(['bar']);
    return _ScrollWithBar(
      from: from,
      to: to,
      bar: (progress) =>
          source.builder(['bar'], <String, Object>{'progress': progress}),
      child: source.child(['child']),
    );
  },
  'GalleryQuery': (context, source) {
    final id = source.v<String>(['id']) ?? '';
    source.isMap(['builder']);
    return Consumer(
      builder: (context, ref, _) {
        final images = id.isEmpty
            ? const <GalleryEntry>[]
            : ref.watch(galleryProvider(id)).value;
        return source.builder(
          ['builder'],
          <String, Object>{
            'loaded': images != null,
            'count': images?.length ?? 0,
            'images': <Object>[
              for (var i = 0; i < (images?.length ?? 0); i++)
                <String, Object>{'index': i, 'label': images![i].label ?? ''},
            ],
          },
        );
      },
    );
  },
  'GalleryTile': (context, source) => _GalleryTile(
    id: source.v<String>(['id']) ?? '',
    index: source.v<int>(['index']) ?? 0,
  ),
};

class _GalleryTile extends ConsumerWidget {
  const _GalleryTile({required this.id, required this.index});

  final String id;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images = ref.watch(galleryProvider(id)).value;
    if (images == null || index < 0 || index >= images.length) {
      return const SizedBox.shrink();
    }
    return GalleryTile(
      entry: images[index],
      charId: id,
      onTap: () => openCharacterGalleryViewer(
        context,
        ref,
        charId: id,
        entries: images,
        initialIndex: index,
      ),
    );
  }
}

/// Holds [child] to [maxHeight] until it is opened. Text that already fits
/// is shown as it is, with nothing to press.
class _Collapsible extends StatefulWidget {
  const _Collapsible({
    required this.maxHeight,
    required this.child,
    this.color,
  });

  final double maxHeight;
  final Color? color;
  final Widget child;

  @override
  State<_Collapsible> createState() => _CollapsibleState();
}

class _CollapsibleState extends State<_Collapsible> {
  bool _expanded = false;
  bool _overflows = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth == 0 && !_expanded) {
      final overflows = n.metrics.maxScrollExtent > 1;
      if (overflows != _overflows) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _overflows = overflows);
        });
      }
    }
    // Not the page's own scrolling.
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = _overflows && !_expanded;
    final limit =
        MediaQuery.textScalerOf(context).scale(widget.maxHeight / 4) * 4;
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: collapsed ? _toggle : null,
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white,
                  collapsed ? const Color(0x1AFFFFFF) : Colors.white,
                ],
                stops: const [0.45, 1],
              ).createShader(bounds),
              // Closed, a tap opens the text instead of following a link.
              child: AbsorbPointer(
                absorbing: collapsed,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: _expanded ? double.infinity : limit,
                  ),
                  // Lays the child out in full and reports what does not fit.
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: _onMetrics,
                    child: SingleChildScrollView(
                      primary: false,
                      physics: const NeverScrollableScrollPhysics(),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_overflows)
            Semantics(
              button: true,
              expanded: _expanded,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  mouseCursor: SystemMouseCursors.click,
                  onTap: _toggle,
                  child: SizedBox(
                    height: 48,
                    child: Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A scrolling column with a bar over its top that learns how far it has
/// scrolled.
class _ScrollWithBar extends StatefulWidget {
  const _ScrollWithBar({
    required this.from,
    required this.to,
    required this.bar,
    required this.child,
  });

  final double from;
  final double to;
  final Widget Function(double progress) bar;
  final Widget child;

  @override
  State<_ScrollWithBar> createState() => _ScrollWithBarState();
}

class _ScrollWithBarState extends State<_ScrollWithBar> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _progress {
    final offset = _controller.hasClients ? _controller.offset : 0.0;
    final span = widget.to - widget.from;
    if (span <= 0) return offset >= widget.to ? 1 : 0;
    return ((offset - widget.from) / span).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _controller,
              child: widget.child,
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => widget.bar(_progress),
          ),
        ),
      ],
    );
  }
}
