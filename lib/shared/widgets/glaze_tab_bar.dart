import 'package:flutter/material.dart';

import '../theme/theme_widgets/theme_element.dart';
import 'glaze_tab_bar_strips.dart';

class GlazeTabItem {
  final String label;
  final IconData icon;

  const GlazeTabItem({required this.label, required this.icon});
}

/// How a [GlazeTabBar] draws itself.
enum GlazeTabBarStyle {
  /// Equal-width tabs in a bordered track, the active one filled with the
  /// accent. The app default: it reads as a control at a glance, which is what
  /// a strip sitting inside a busy sheet or screen header needs.
  pill,

  /// No container at all — labels with an accent rule under the active one.
  /// For a strip that heads a surface it does not own, where a filled pill
  /// would outweigh the content it introduces.
  underline,
}

/// The Glaze segmented control. Tap, swipe-on-the-strip and (for [pill]) a
/// scrolling track once there are more tabs than fit.
class GlazeTabBar extends StatelessWidget {
  final List<GlazeTabItem> tabs;
  final int activeIndex;
  final ValueChanged<int> onChanged;
  final GlazeTabBarStyle style;

  const GlazeTabBar({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.onChanged,
    this.style = GlazeTabBarStyle.pill,
  });

  @override
  Widget build(BuildContext context) => ThemeElement(
    name: 'tabs',
    classic: _classic,
    data: () => {
      'style': style.name,
      'current': activeIndex,
      'tabs': <Object>[
        for (final (i, tab) in tabs.indexed)
          <String, Object>{
            'index': i,
            'label': tab.label,
            'active': i == activeIndex,
          },
      ],
    },
    parts: () => {
      'icons': <Widget>[for (final tab in tabs) Icon(tab.icon)],
    },
    on: () => {
      'select': (args) {
        final i = args['index'];
        if (i is int && i >= 0 && i < tabs.length) onChanged(i);
      },
    },
  );

  Widget _classic(BuildContext context) {
    return switch (style) {
      GlazeTabBarStyle.pill => PillTabStrip(
        tabs: tabs,
        activeIndex: activeIndex,
        onChanged: onChanged,
      ),
      GlazeTabBarStyle.underline => UnderlineTabStrip(
        tabs: tabs,
        activeIndex: activeIndex,
        onChanged: onChanged,
      ),
    };
  }
}
