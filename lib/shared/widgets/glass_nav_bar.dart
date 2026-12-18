import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/guides/guide_anchor.dart';
import '../shell/nav_height_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_layout.dart';
import '../theme/theme_widgets/theme_widget_view.dart';
import 'glass_surface.dart';
import 'nav_tab_button.dart';
import '../shell/shell_tabs.dart';

/// The shell's tab bar along the bottom of a phone held upright.
class GlassNavBar extends ConsumerStatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const GlassNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  ConsumerState<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends ConsumerState<GlassNavBar> {
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && mounted) {
      ref.read(navHeightProvider.notifier).state = box.size.height;
    }
  }

  @override
  Widget build(BuildContext context) {
    // A theme may draw the tab bar itself (layout.app.slots.navBar); Glaze's
    // own stays underneath as its `Original`. Measured either way: screens
    // pad their bodies by the bar's height.
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final tabs = watchShellTabs(context, ref);
    return KeyedSubtree(
      key: _key,
      child: ThemeSlot(
        slot: 'navBar',
        extra: <String, Object>{
          'tabs': <Object>[
            for (final tab in tabs)
              <String, Object>{
                'index': tab.branch,
                'label': tab.item.text,
                'active': tab.branch == widget.currentIndex,
              },
          ],
          'currentTab': widget.currentIndex,
        },
        onEvent: (name, args) {
          if (name != 'selectTab') return false;
          final index = args['index'];
          final branches = {
            for (final tab in tabs) tab.branch,
          };
          if (index is int && branches.contains(index)) {
            handleNavTabTap(
              context,
              ref,
              index: index,
              currentIndex: widget.currentIndex,
              onTap: widget.onTap,
            );
          }
          return true;
        },
        child: _buildOwn(context),
      ),
    );
  }

  Widget _buildOwn(BuildContext context) {
    if (GlazeAppLayout.of(context).navBar == AppNavBarStyle.bar) {
      return _buildBar(context);
    }
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final isIosLikeTargetPlatform =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      // Every tab takes an equal share of the bar, so a long label or a
      // large system font can never push the tabs past the right edge.
      child: Row(
        children: [
          for (final button in _buttons(
            context,
            ref,
            currentIndex: widget.currentIndex,
            onTap: widget.onTap,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            expand: true,
          ))
            Expanded(child: button),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        (isIosLikeTargetPlatform ? 6 : 16) + bottomPad,
      ),
      child: GuideAnchor(
        id: GuideIds.navBar,
        child: GlassSurface(
          enableRipple: true,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.cs.outlineVariant),
          child: row,
        ),
      ),
    );
  }
}

extension on _GlassNavBarState {
  /// The `bar` app layout: a solid strip along the bottom edge, the active tab
  /// in an accent capsule, no glass and no ripple.
  Widget _buildBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: GuideAnchor(
          id: GuideIds.navBar,
          child: SizedBox(
            height: 72,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final button in _buttons(
                  context,
                  ref,
                  currentIndex: widget.currentIndex,
                  onTap: widget.onTap,
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  expand: true,
                  capsule: true,
                ))
                  Expanded(child: button),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Width of [GlassNavRail]'s glass pill.
const double kGlassNavRailWidth = 76;

/// Gap between [GlassNavRail]'s pill and the content beside it, and between
/// the pill and the screen edge.
const double kGlassNavRailMargin = 10;

/// How much horizontal room [GlassNavRail] takes from its edge — the left one
/// when [left], else the right — including the safe-area inset it sits in and
/// the gap between the pill and the content beside it.
double glassNavRailExtent(BuildContext context, {required bool left}) {
  final padding = MediaQuery.paddingOf(context);
  return (left ? padding.left : padding.right) +
      kGlassNavRailMargin * 2 +
      kGlassNavRailWidth;
}

/// The same tabs as [GlassNavBar], down one side of a phone held sideways,
/// where a bottom bar would eat a fifth of the short side.
///
/// The pill runs the full height of the screen inside the safe area, with the
/// tabs spread evenly along it, so each one is a large target under the thumb.
/// It sits inside its side's safe-area inset, so neither the pill nor the
/// content beside it ever lands under a notch or camera cutout.
class GlassNavRail extends ConsumerWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  /// Along the left edge instead of the right.
  final bool left;

  const GlassNavRail({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.left = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final padding = MediaQuery.paddingOf(context);
    final bar = GlazeAppLayout.of(context).navBar == AppNavBarStyle.bar;
    final buttons = _buttons(
      context,
      ref,
      currentIndex: currentIndex,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      expand: true,
      capsule: bar,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        (left ? padding.left : 0) + kGlassNavRailMargin,
        padding.top + kGlassNavRailMargin,
        (left ? 0 : padding.right) + kGlassNavRailMargin,
        padding.bottom + kGlassNavRailMargin,
      ),
      child: GuideAnchor(
        id: GuideIds.navBar,
        child: GlassSurface(
          enableRipple: !bar,
          borderRadius: BorderRadius.circular(bar ? 999 : 20),
          border: Border.all(color: context.cs.outlineVariant),
          child: SizedBox(
            width: kGlassNavRailWidth,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final column = Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: buttons,
                  ),
                );
                // Normally the tabs spread over the whole height. On a screen
                // too short for them (large font scale on a small phone) the
                // column keeps its natural height and scrolls instead.
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: column,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> _buttons(
  BuildContext context,
  WidgetRef ref, {
  required int currentIndex,
  required ValueChanged<int> onTap,
  required EdgeInsets padding,
  bool expand = false,
  bool capsule = false,
}) => [
  // The active theme's tabs, or Glaze's four (shell_tabs.dart).
  for (final tab in watchShellTabs(context, ref))
    GuideAnchor(
      id: tab.branch < kNavTabItems.length ? GuideIds.navTab(tab.branch) : null,
      child: _maybeExpand(
        expand,
        NavTabButton(
          item: tab.item,
          isActive: tab.branch == currentIndex,
          padding: padding,
          capsule: capsule,
          onTap: () => handleNavTabTap(
            context,
            ref,
            index: tab.branch,
            currentIndex: currentIndex,
            onTap: onTap,
          ),
        ),
      ),
    ),
];

Widget _maybeExpand(bool expand, Widget button) =>
    expand ? SizedBox(width: double.infinity, child: button) : button;
