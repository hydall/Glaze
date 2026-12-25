import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/theme_preset.dart';
import '../theme/theme_provider.dart';
import '../theme/theme_widgets/glaze_widget_catalog.dart';
import '../theme/theme_widgets/theme_widgets_spec.dart';
import '../widgets/nav_tab_button.dart';

/// The shell branch of the first theme page tab; page tab `n` is branch
/// `kThemeTabBranchBase + n`, at [themeTabRoute] `n`.
const kThemeTabBranchBase = 4;

/// The route of theme page tab [n] (`/tab/0` … `/tab/3`).
String themeTabRoute(int n) => '/tab/$n';

/// One tab of the tab bar: the shell branch it opens and how it looks.
@immutable
class ShellTab {
  const ShellTab({required this.branch, required this.item});

  final int branch;
  final NavTabItem item;
}

/// The tab bar's tabs: the active theme's `tabs` ([ThemeWidgetsSpec.tabs])
/// in its order, or Glaze's four.
///
/// A Glaze tab keeps its own label and icon unless the theme gives one; a
/// page tab takes the theme's label (a key of its strings, or the text) and
/// `GlazeIcon` name. Glaze tabs the theme leaves out are hidden, not gone:
/// their routes still open.
List<ShellTab> resolveShellTabs(ThemeWidgetsSpec spec, String languageCode) {
  if (spec.tabs.isEmpty) {
    return [
      for (var i = 0; i < kNavTabItems.length; i++)
        ShellTab(branch: i, item: kNavTabItems[i]),
    ];
  }
  final strings = spec.stringsFor(languageCode);
  String? label(ThemeTab tab) =>
      tab.label == null ? null : (strings[tab.label] ?? tab.label);
  final out = <ShellTab>[];
  var pageTab = 0;
  for (final tab in spec.tabs) {
    final icon = glazeIconNamed(tab.icon);
    final glaze = tab.glaze;
    if (glaze != null) {
      final branch = kGlazeTabs[glaze]!;
      final own = kNavTabItems[branch];
      out.add(
        ShellTab(
          branch: branch,
          item: NavTabItem(
            labelKey: own.labelKey,
            svgPath: own.svgPath,
            label: label(tab),
            icon: icon,
          ),
        ),
      );
    } else {
      out.add(
        ShellTab(
          branch: kThemeTabBranchBase + pageTab++,
          item: NavTabItem(
            label: label(tab) ?? tab.page,
            icon: icon ?? Icons.circle_outlined,
          ),
        ),
      );
    }
  }
  return out;
}

/// The page tab at shell [branch]: which theme page it shows, or null.
String? themeTabPage(ThemeWidgetsSpec spec, int branch) {
  var n = kThemeTabBranchBase;
  for (final tab in spec.tabs) {
    if (tab.page == null) continue;
    if (n == branch) return tab.page;
    n++;
  }
  return null;
}

/// [resolveShellTabs] for the active theme, in [context]'s language.
List<ShellTab> watchShellTabs(BuildContext context, WidgetRef ref) {
  final spec = ref.watch(
    themeProvider.select((s) => s.activePreset.appLayoutValue.widgets),
  );
  return resolveShellTabs(
    spec,
    Localizations.maybeLocaleOf(context)?.languageCode ?? 'en',
  );
}
